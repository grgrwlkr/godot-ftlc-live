@tool
extends RefCounted
## Track source contents, including edits made within one filesystem timestamp tick.

const MAX_FILES := 512
const MAX_HASH_BYTES := 16 * 1024 * 1024

var _known: Dictionary = {}
var _scan_id := -1
var _sample: Dictionary = {}
var _small := false


func reset(source: String) -> void:
	_finish_sample()
	_known.clear()
	_small = false
	if not source.is_empty():
		_known[source] = _fingerprint(source)


func interval_ms() -> int:
	# Keep the old I/O budget for large collections of dependencies.
	return 40 if _small else 85


# The worker owns the new snapshot until the task joins. It never reads the
# scene tree. No per-frame I/O is needed while the editor waits for a save.
func start_sample(source := "", dependencies := "") -> void:
	_sample = {}
	var root := ProjectSettings.globalize_path("res://") if not dependencies.is_empty() else ""
	_scan_id = WorkerThreadPool.add_task(_sample_paths.bind(_known, _sample, source, dependencies, root),
			false, "FTLC Live source check")


func sampling() -> bool:
	return _scan_id >= 0


func sample_ready() -> bool:
	return sampling() and WorkerThreadPool.is_task_completed(_scan_id)


func collect() -> bool:
	_finish_sample()
	_known = _sample.snapshot
	_small = _sample.get("small", _small)
	return _sample.changed


func problem() -> String:
	return _sample.get("error", "")


func _finish_sample() -> void:
	if sampling():
		WorkerThreadPool.wait_for_task_completion(_scan_id)
		_scan_id = -1


static func _sample_paths(known: Dictionary, sample: Dictionary, source: String, dependencies: String, root: String) -> void:
	var snapshot := {}
	for path in known:
		snapshot[path] = _fingerprint(path)
	sample["snapshot"] = snapshot
	sample["changed"] = known != snapshot
	if sample.changed or source.is_empty():
		return
	# Refresh the dependency list only if the compile still matches the
	# watched version. A new header belongs to the next watch set.
	sample["small"] = false
	if dependencies.is_empty():
		_track_failed_includes(source, snapshot)
	else:
		sample["error"] = _track(source, dependencies, root, sample)


# A failed compile can produce no .d file. Track local quoted includes until
# a successful build supplies the authoritative, preprocessed dependency list.
static func _track_failed_includes(source: String, snapshot: Dictionary) -> void:
	var includes := RegEx.create_from_string('(?m)^\\s*#\\s*include\\s*"([^"\\n]+)"')
	var queue := [source]
	var seen := {}
	var remaining := MAX_HASH_BYTES
	while not queue.is_empty() and seen.size() < MAX_FILES:
		var path: String = queue.pop_back()
		if seen.has(path):
			continue
		seen[path] = true
		if not FileAccess.file_exists(path):
			continue
		var file := FileAccess.open(path, FileAccess.READ)
		if not file:
			continue
		remaining -= file.get_length()
		if remaining < 0:
			break
		var contents := file.get_as_text()
		file.close()
		for match_ in includes.search_all(contents):
			if snapshot.size() >= MAX_FILES or queue.size() >= MAX_FILES:
				return
			var name := match_.get_string(1)
			if name.is_absolute_path():
				continue
			var dep := path.get_base_dir().path_join(name).simplify_path()
			if not snapshot.has(dep):
				snapshot[dep] = _fingerprint(dep)
			if not seen.has(dep):
				queue.append(dep)


# -MT live removes the output path from make syntax. FTLC escapes blanks
# and continuations in paths, including when an editor project contains spaces.
static func _track(source: String, dep_path: String, root: String, sample: Dictionary) -> String:
	var paths := {source: true}
	if not FileAccess.file_exists(dep_path):
		return "FTLC did not write the dependency list."
	var dep := FileAccess.get_file_as_string(dep_path)
	var colon := dep.find(":")
	if colon < 0:
		return "Invalid FTLC dependency list."
	for path in parse_make_paths(dep.substr(colon + 1)):
		var absolute := path if path.is_absolute_path() else root.path_join(path)
		paths[absolute.simplify_path()] = true
	if paths.size() > MAX_FILES:
		return "This preview exceeds the %d file watch limit." % MAX_FILES
	var bytes := 0
	var snapshot := {}
	for path in paths:
		var file := FileAccess.open(path, FileAccess.READ)
		if file:
			bytes += file.get_length()
			file.close()
		if bytes > MAX_HASH_BYTES:
			return "Watched sources exceed 16 MiB."
		# A post-build validation sample already covered known paths. Keep
		# those hashes so a racing save cannot become the "unchanged" baseline.
		snapshot[path] = sample.snapshot[path] if sample.snapshot.has(path) else _fingerprint(path)
	sample.snapshot = snapshot
	sample.small = bytes <= 256 * 1024 and paths.size() <= 8
	return ""


static func parse_make_paths(input: String) -> PackedStringArray:
	var paths := PackedStringArray()
	var token := ""
	var escaped := false
	for ch in input.replace("\\\r\n", " ").replace("\\\n", " "):
		if escaped:
			token += ch
			escaped = false
		elif ch == "\\":
			escaped = true
		elif ch in [" ", "\t", "\r", "\n"]:
			if not token.is_empty():
				paths.append(token.replace("$$", "$"))
				token = ""
		else:
			token += ch
	if not token.is_empty():
		paths.append(token.replace("$$", "$"))
	return paths


static func _fingerprint(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "missing"
	return FileAccess.get_sha256(path)
