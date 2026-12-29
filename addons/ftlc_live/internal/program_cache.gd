@tool
extends RefCounted
## Cache only this session's exact compiler outputs. The compiler always runs,
## even for an undo. Never infer equivalence from timestamps or source text.

const MAX_IMAGES := 8
const MAX_BYTES := 2 * 1024 * 1024
const VALUE_NOTE := ": note: '#pragma message: FTLC-Live/value/1 "
var _recent: Array[Dictionary] = []


# Only consume the reserved notes produced by FTLC_LIVE. The remaining
# diagnostics go to the console as usual. Never interpret arbitrary arguments.
static func read_values(diagnostics: String, compile_ok := true) -> Dictionary:
	var args := PackedStringArray()
	if not diagnostics.contains(VALUE_NOTE):
		return {"args": args, "warnings": diagnostics.strip_edges()}
	var name := RegEx.create_from_string("^[A-Za-z][A-Za-z0-9_]{0,31}$")
	var literal := RegEx.create_from_string("^(?:0[xX][0-9a-fA-F]{1,6}|[+-]?(?:(?:0|[1-9][0-9]*)(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?)$")
	var warnings := PackedStringArray()
	for raw in diagnostics.split("\n"):
		var line := raw.trim_suffix("\r")
		var offset := line.find(VALUE_NOTE)
		if offset < 0:
			warnings.append(line)
			continue
		if not compile_ok:
			continue
		var fields := line.substr(offset + VALUE_NOTE.length()).trim_suffix("'").split(" ")
		if not line.ends_with("'") or fields.size() != 2 or not name.search(fields[0]):
			return {"error": "FTLC_LIVE expects an identifier and a numeric literal."}
		var key := "@" + fields[0]
		if args.has(key) or args.size() >= 32:
			return {"error": "FTLC_LIVE keys must be unique. Use at most 16 per program."}
		if fields[1].length() > 40 or not literal.search(fields[1]):
			return {"error": "FTLC_LIVE %s expects a decimal number or an RGB literal." % fields[0]}
		args.append(key)
		args.append(fields[1])
	return {"args": args, "warnings": "\n".join(warnings).strip_edges()}


# Called on the compiler's reader thread before it joins. The session cancels
# and joins that thread before touching the cache or starting the next build.
func accept(staging: String, serial: int) -> Dictionary:
	var image := _read_small(staging)
	if image.is_empty():
		# An unusually large program still works, without occupying the cache.
		return {"path": staging, "reused": false}
	for i in _recent.size():
		var old := _recent[i]
		if old.bytes != image:
			continue
		# A previous program can modify its own files. Recheck the actual
		# disk copy before selecting it, including after a failed build.
		if _read_small(old.path) == image:
			_recent.remove_at(i)
			_recent.push_front(old)
			DirAccess.remove_absolute(staging)
			return {"path": old.path, "reused": true}
	var path := "%s-%d" % [staging, serial]
	if DirAccess.rename_absolute(staging, path) != OK:
		return {"path": staging, "reused": false}
	_recent.push_front({"path": path, "bytes": image})
	if _recent.size() > MAX_IMAGES:
		_remove(_recent.pop_back().path)
	return {"path": path, "reused": false}


func clear() -> void:
	for item in _recent:
		_remove(item.path)
	_recent.clear()


static func _remove(path: String) -> void:
	DirAccess.remove_absolute(path)


static func _read_small(path: String) -> PackedByteArray:
	var directory := DirAccess.open(path.get_base_dir())
	if not directory or directory.is_link(path.get_file()) or not directory.file_exists(path.get_file()):
		return PackedByteArray()
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return PackedByteArray()
	var length := file.get_length()
	if length < 1 or length > MAX_BYTES:
		return PackedByteArray()
	var bytes := file.get_buffer(length)
	return bytes if bytes.size() == length else PackedByteArray()
