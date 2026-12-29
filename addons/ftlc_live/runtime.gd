extends Node
## Optional native step API. Nothing starts on import, on entering the tree or
## on opening the editor. The running game explicitly selects a trusted source
## or executable and calls poll() once per frame.

signal activated
signal reply(value: Variant)
signal failed(stage: String, detail: String)

const Session := preload("internal/session.gd")
const Channel := preload("internal/step_channel.gd")

var timeout_ms := 3000
var _build := Session.new()
var _active: Channel
var _candidate: Channel
var _previous: Channel
var _input := ""
var _probe := ""
var _decode: Callable
var _verified := false
var _watch := false


## A compact diagnostic for a game overlay. 'failed' keeps the full text.
static func summary(detail: String) -> String:
	var lines := detail.strip_edges().split("\n", false)
	for line in lines:
		var at := line.find(": error:")
		if at >= 0:
			return line.left(at).get_file() + line.substr(at)
	if lines.size() > 1 and lines[0].begins_with("Exit "):
		return lines[1].strip_edges()
	return lines[0] if lines.size() else ""


func _init() -> void:
	_build.built.connect(_launch)
	_build.confirmed.connect(_confirm)
	_build.failed.connect(_build_error)
	_build.status_changed.connect(_phase)


func _exit_tree() -> void:
	stop()


func start_source(source: String, probe: String, decode: Callable, compiler := "") -> void:
	if not _prepare(probe, decode):
		return
	_watch = true
	var tool := compiler if not compiler.is_empty() else Session.find_compiler()
	_build.start(ProjectSettings.globalize_path(source), tool, true)


func start_executable(path: String, probe: String, decode: Callable) -> void:
	if not _prepare(probe, decode):
		return
	if not path.is_absolute_path() or path.contains("://") or not FileAccess.file_exists(path):
		failed.emit("Source", "Choose an existing native executable on disk.")
		return
	_launch(path)


func _prepare(probe: String, decode: Callable) -> bool:
	stop()
	if (
		Engine.is_editor_hint()
		or not is_inside_tree()
		or not Channel.valid(probe)
		or not decode.is_valid()
	):
		failed.emit("Setup", "Start in a running scene with a test input and a decoder.")
		return false
	_probe = probe
	_decode = decode
	return true


func stop() -> void:
	_discard()
	_retire()
	_input = ""
	if _active != null:
		_active.stop()
		_active = null
	_build.stop()
	_decode = Callable()
	_watch = false


func available() -> bool:
	return _active != null and not _active.pending


## Counts byte-identical builds selected by the compiler cache for this node.
func reuse_count() -> int:
	return _build.reuse_count


func child_pid() -> int:
	return _active.pid() if _active != null else 0


func submit(input: String) -> bool:
	if not available() or not _active.send(input, timeout_ms):
		return false
	_input = input
	return true


func poll() -> void:
	_build.tick()
	if _candidate != null:
		var test := _candidate.poll()
		if not test.is_empty():
			if test.has("error") or not _decode.is_valid() or _decode.call(test.line) == null:
				_discard()
				failed.emit("Probe", test.get("error", "The decoder rejected the test reply."))
			elif _watch:
				_build.confirm_build()
			else:
				_confirm()
	var value: Variant = null
	if _active != null:
		var response := _active.poll()
		if not response.is_empty():
			if response.has("line") and _decode.is_valid():
				value = _decode.call(response.line)
			if value == null:
				_active.stop()
				_active = _previous
				_previous = null
				if _active != null and not _input.is_empty():
					if not _active.send(_input, timeout_ms):
						_active.stop()
						_active = null
				failed.emit("Step", response.get("error", "The decoder rejected the native reply."))
			else:
				_input = ""
				_retire()
	if _verified and (_active == null or not _active.pending):
		# Keep a proven build until a real request passes validation.
		if _previous == null:
			_previous = _active
		elif _active != null:
			_active.stop()
		_active = _candidate
		_candidate = null
		_verified = false
		activated.emit()
	if value != null:
		reply.emit(value)


func _retire() -> void:
	if _previous != null:
		_previous.stop()
		_previous = null


func _confirm() -> void:
	_verified = _candidate != null


func _discard() -> void:
	_verified = false
	if _candidate != null:
		_candidate.stop()
		_candidate = null


func _phase(phase: int) -> void:
	if phase == Session.Phase.PENDING:
		_discard()


func _launch(path: String, args := PackedStringArray()) -> void:
	_discard()
	_candidate = Channel.new()
	if not _candidate.start(path, args, _probe, timeout_ms):
		_discard()
		failed.emit("Run", "Could not launch the native program.")


func _build_error(stage: String, detail: String) -> void:
	_discard()
	failed.emit(stage, detail)
