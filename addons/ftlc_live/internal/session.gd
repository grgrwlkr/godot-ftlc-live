@tool
extends RefCounted
## One explicitly armed file. A newer edit always invalidates an older job.

const Child := preload("process.gd")
const Watcher := preload("watcher.gd")
const ProgramCache := preload("program_cache.gd")
const INCLUDE_DIR := "res://addons/ftlc_live/include"
const DEBOUNCE_MS := 32
const SLIDER_MS := 32
const LIVE_SLIDER_MS := 16

enum Phase { STOPPED, WATCHING, PENDING, COMPILING, RUNNING }

signal status_changed(phase: Phase)
signal completed(frame: Dictionary, elapsed_ms: int, recompiled: bool)
signal failed(stage: String, detail: String)
signal built(path: String, args: PackedStringArray)
signal confirmed

var phase := Phase.STOPPED
var source := ""
var compiler := ""
var compile_count := 0
var run_count := 0
var reuse_count := 0
var reused_program := false
var run_timing := {}
var build_timing := {}
var compile_timeout_ms := 15000
var run_timeout_ms := 5000

var _child := Child.new()
var _programs := ProgramCache.new()
var _watcher := Watcher.new()
var _workspace := ""
var _binary := ""
var _staging := ""
var _deps := ""
var _next_poll := 0
var _due := 0
var _stable_after := 0
var _started := 0
var _needs_compile := true
var _compiled := false
var _recompiled := false
var _settings := {}
var _source_args := PackedStringArray()
var _warnings := ""
var _rerun := false
var _pending_result: Dictionary = {}
var _validating := false
var _build_only := false
var _confirm_requested := false
var _confirming := false


static func find_compiler() -> String:
	var candidates := PackedStringArray()
	if OS.has_environment("FTLC"):
		candidates.append(OS.get_environment("FTLC"))
	var home := OS.get_environment("HOME")
	candidates.append(home.path_join(".local/bin/ftlc"))
	candidates.append("/opt/homebrew/bin/ftlc")
	candidates.append("/usr/local/bin/ftlc")
	for directory in OS.get_environment("PATH").split(":", false):
		if directory.is_absolute_path():
			candidates.append(directory.path_join("ftlc"))
	for path in candidates:
		if path.is_absolute_path() and FileAccess.file_exists(path):
			return path
	return ""


func start(file: String, tool: String, build_only := false) -> void:
	stop()
	_build_only = build_only
	if not file.is_absolute_path() or not FileAccess.file_exists(file):
		failed.emit("Source", "Choose an existing .cpp file.")
		return
	if not tool.is_absolute_path() or not FileAccess.file_exists(tool):
		failed.emit("Compiler", "Choose the FTLC executable in Settings.")
		return
	source = file.simplify_path()
	compiler = tool
	var root := OS.get_cache_dir().path_join("godot-ftlc-live")
	if DirAccess.make_dir_recursive_absolute(root) != OK:
		failed.emit("Cache", "Cannot create a private working directory.")
		return
	var dir := root.path_join("%d-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec(), get_instance_id()])
	if DirAccess.make_dir_absolute(dir) != OK:
		failed.emit("Cache", "Cannot create a unique working directory.")
		return
	_workspace = dir
	_staging = dir.path_join("preview")
	_deps = dir.path_join("preview.d")
	_settings.clear()
	_watcher.reset(source)
	_next_poll = 0
	_queue(0, true)


func stop() -> void:
	_confirming = false
	_confirm_requested = false
	_child.cancel()
	_programs.clear()
	_watcher.reset("")
	_pending_result = {}
	_validating = false
	_compiled = false
	_rerun = false
	if not _workspace.is_empty():
		for path in [_staging, _deps]:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(path)
		DirAccess.remove_absolute(_workspace)
		_workspace = ""
	_binary = ""
	_source_args.clear()
	reused_program = false
	_set_phase(Phase.STOPPED)


func rebuild() -> void:
	if phase != Phase.STOPPED:
		_queue(0, true)


# After the game's probe, validate the source once more before switching.
func confirm_build() -> void:
	if _build_only and phase == Phase.WATCHING and _compiled:
		_confirm_requested = true
		_next_poll = 0


func set_parameters(values: Dictionary) -> void:
	_settings = values.duplicate()
	if phase == Phase.STOPPED or not _compiled:
		return
	if phase == Phase.RUNNING:
		_rerun = true
	elif phase == Phase.WATCHING or (phase == Phase.PENDING and not _needs_compile):
		_queue(LIVE_SLIDER_MS if _child.reusable() else SLIDER_MS, false)


func tick() -> void:
	if phase == Phase.STOPPED:
		return
	if phase == Phase.WATCHING and _child.idle_failed():
		_fail("Run", "Parameter process stopped unexpectedly. Rebuild to restart it.")
		return
	var now := Time.get_ticks_msec()
	if _watcher.sample_ready():
		if _watcher.collect():
			_queue(DEBOUNCE_MS, true)
		elif _confirming:
			_confirming = false
			confirmed.emit()
			return
		elif _validating:
			_validating = false
			var finished := _pending_result
			_pending_result = {}
			_on_response(finished)
			return
	if phase == Phase.PENDING and now >= _due:
		_started = now
		_recompiled = _needs_compile
		if _needs_compile:
			_compile()
		else:
			_run()
	elif phase == Phase.COMPILING or phase == Phase.RUNNING:
		if _pending_result.is_empty() and now >= _stable_after:
			# Validate against a snapshot requested *after* decoding. A save can
			# arrive between the polling interval and the last output byte.
			_pending_result = _child.poll()
	if not _watcher.sampling() and (now >= _next_poll or not _pending_result.is_empty()):
		_next_poll = now + _watcher.interval_ms()
		_confirming = _confirm_requested
		_confirm_requested = false
		_validating = not _pending_result.is_empty()
		if _validating and phase == Phase.COMPILING and _pending_result.has("code"):
			_watcher.start_sample(source, _deps if _pending_result.code == 0 else "")
		else:
			_watcher.start_sample()


func _queue(delay: int, compile_again: bool) -> void:
	_confirming = false
	_confirm_requested = false
	if compile_again or not _child.reusable():
		_child.cancel()
	_pending_result = {}
	_validating = false
	_rerun = false
	# Overlap compilation with the quiet period, but never run or report a
	# build until the quiet period and a fresh source check both complete.
	_stable_after = Time.get_ticks_msec() + delay
	_due = 0 if compile_again else _stable_after
	_needs_compile = compile_again
	if compile_again:
		_compiled = false
	_set_phase(Phase.PENDING)


# Large projects can live on slow storage. The worker checks paths and
# retires the old dependency file before spawning the compiler.
static func _prepare_files(file: String, staging: String, deps: String) -> Dictionary:
	if not FileAccess.file_exists(file):
		return {"stage": "Source", "error": "File missing. Restore it to resume."}
	for path in [staging, deps]:
		if FileAccess.file_exists(path) and DirAccess.remove_absolute(path) != OK:
			return {"stage": "Cache", "error": "Cannot replace a previous build."}
	return {}


func _compile() -> void:
	var args := PackedStringArray(["--cache=off", "--color=never", "-O0"])
	args.append("-DFTLC_LIVE_STEPS=1" if _build_only else "-DFTLC_LIVE_BINARY=1")
	args.append("-DFTLC_LIVE_VALUES=1")
	args.append_array(["-I", ProjectSettings.globalize_path(INCLUDE_DIR),
		"-MMD", "-MT", "live", "-MF", _deps, source, "-o", _staging])
	compile_count += 1
	if not _child.start(compiler, args, compile_timeout_ms, false,
			_programs.accept.bind(_staging, compile_count), _prepare_files.bind(source, _staging, _deps)):
		_fail("Compile", "Cannot launch FTLC. Check the compiler path and permissions.")
		return
	_set_phase(Phase.COMPILING)


func _run() -> void:
	_rerun = false
	var args := PackedStringArray()
	for key in _settings:
		args.append(key)
		args.append(String.num(_settings[key], 12))
	args.append_array(_source_args)
	run_count += 1
	if _child.reusable():
		if not _child.request(args, run_timeout_ms):
			_fail("Run", "Could not update the parameter process. Rebuild to restart it.")
			return
	elif not _child.start(_binary, args, run_timeout_ms, true):
		_fail("Run", "Cannot launch the compiled preview.")
		return
	_set_phase(Phase.RUNNING)


func _on_response(result: Dictionary) -> void:
	if phase == Phase.RUNNING and _rerun:
		_queue(0 if _child.reusable() else SLIDER_MS, false)
		return
	var stage := "Compile" if phase == Phase.COMPILING else "Run"
	if result.has("error"):
		_fail(result.get("stage", stage), result.error)
		return
	if result.code != 0:
		var diagnostic: String = result.err
		if phase == Phase.COMPILING:
			diagnostic = ProgramCache.read_values(diagnostic, false).warnings
		var detail := ("%s\n%s" % [diagnostic, result.out]).strip_edges()
		_fail(stage, "Exit %d\n%s" % [result.code, detail])
		return
	if phase == Phase.COMPILING:
		var problem := _watcher.problem()
		if not problem.is_empty():
			_fail("Watch", problem)
			return
		var notes := ProgramCache.read_values(result.err)
		if notes.has("error"):
			_fail("Compile", notes.error)
			return
		_source_args = notes.args
		_warnings = notes.warnings
		_binary = result.program.path
		build_timing = result.timing
		reused_program = result.program.reused
		if reused_program:
			reuse_count += 1
		_compiled = true
		if _build_only:
			_set_phase(Phase.WATCHING)
			built.emit(_binary, _source_args)
			return
		_run()
		return
	var frame: Dictionary = result.frame
	run_timing = result.timing
	frame["diagnostics"] = ("%s\n%s" % [_warnings, result.err]).strip_edges()
	for key in _settings.keys():
		if not frame.controls.has(key):
			_settings.erase(key)
	_set_phase(Phase.WATCHING)
	completed.emit(frame, Time.get_ticks_msec() - _started, _recompiled)


func _set_phase(next: Phase) -> void:
	phase = next
	status_changed.emit(next)


func _fail(stage: String, detail: String) -> void:
	_set_phase(Phase.WATCHING)
	failed.emit(stage, detail.left(16384))
