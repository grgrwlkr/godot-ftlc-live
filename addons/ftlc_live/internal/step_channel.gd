extends RefCounted
## One native step process. Launches off the main thread. Reads and writes
## use nonblocking pipes, with at most one outstanding request.

const PipeWriter := preload("pipe_writer.gd")

var pending := false
var _launch: Thread
var _pipes := {}
var _request := PackedByteArray()
var _written := 0
var _buffer := PackedByteArray()
var _sequence := 0
var _deadline := 0
var _diagnostic := PackedByteArray()
var _exited := false


func pid() -> int:
	return _pipes.get("pid", 0)


func start(path: String, args: PackedStringArray, probe: String, timeout_ms: int) -> bool:
	_launch = Thread.new()
	if _launch.start(_open.bind(path, args)) != OK:
		_launch = null
		return false
	return send(probe, timeout_ms)


static func _open(path: String, args: PackedStringArray) -> Dictionary:
	return OS.execute_with_pipe(path, args, false)


static func valid(input: String) -> bool:
	return (
		not input.is_empty()
		and not input.contains("\n")
		and not input.contains("\r")
		and input.length() <= 4084
		and input.to_utf8_buffer().size() <= 4084
	)


func send(input: String, timeout_ms: int) -> bool:
	if pending or (_launch == null and _pipes.is_empty()) or not valid(input):
		return false
	_deadline = Time.get_ticks_msec() + timeout_ms
	_request = ("%d %s\n" % [_sequence, input]).to_utf8_buffer()
	_written = 0
	pending = true
	# Queue on submission, so the child can compute during rendering.
	if _launch == null:
		_write()
	return true


func _write() -> void:
	if not OS.is_process_running(pid()):
		_exited = true
		return
	_written = PipeWriter.advance(_pipes.stdio, _request, _written)
	if _written == _request.size():
		_request = PackedByteArray()


func poll() -> Dictionary:
	if _launch != null:
		if _launch.is_alive():
			return {}
		_pipes = _launch.wait_to_finish()
		_launch = null
		if _pipes.is_empty():
			return {"error": "Cannot start the native program."}
	if not _request.is_empty() and _written >= 0 and not _exited and Time.get_ticks_msec() < _deadline:
		_write()
	return _read()


func _read() -> Dictionary:
	var running := not _exited and OS.is_process_running(pid())
	_exited = not running
	var err: PackedByteArray = _pipes.stderr.get_buffer(4097)
	if not err.is_empty():
		_diagnostic.append_array(err)
		if _diagnostic.size() > 4096:
			return {"error": "Excessive diagnostics from the native program."}
	if not running:
		var code := OS.get_process_exit_code(pid())
		return {"error": ("Native program exited (code %d). " % code
				+ _diagnostic.get_string_from_utf8()).strip_edges()}
	if _written < 0:
		return {"error": "Cannot write the native request."}
	var chunk: PackedByteArray = _pipes.stdio.get_buffer(32781)
	if not chunk.is_empty():
		if not _request.is_empty():
			return {"error": "Native response before request completion."}
		_buffer.append_array(chunk)
		if not pending or _buffer.size() > 32780 or _buffer.has(0) or _buffer.has(13):
			return {"error": "Invalid native response."}
		var end := _buffer.find(10)
		if end != -1:
			return _line(end)
	if pending and Time.get_ticks_msec() >= _deadline:
		if not _request.is_empty():
			return {"error": "Native request timed out after writing %d of %d bytes." % [
					_written, _request.size()]}
		return {"error": "Native step timed out."}
	return {}


func _line(end: int) -> Dictionary:
	var prefix := "%d " % _sequence
	if end != _buffer.size() - 1 or end <= prefix.length() or end - prefix.length() > 32768:
		return {"error": "Expected exactly one bounded native response."}
	var line := _buffer.get_string_from_utf8()
	if not line.begins_with(prefix) or line.to_utf8_buffer() != _buffer:
		return {"error": "Invalid UTF-8 or response sequence."}
	pending = false
	_sequence = (_sequence + 1) & 0xffffffff
	_buffer = PackedByteArray()
	_diagnostic = PackedByteArray()
	return {"line": line.substr(prefix.length()).trim_suffix("\n")}


func stop() -> void:
	if _launch != null:
		_pipes = _launch.wait_to_finish()
		_launch = null
	if not _pipes.is_empty():
		if not _exited and OS.is_process_running(pid()):
			OS.kill(pid())
		_pipes.stdio.close()
		_pipes.stderr.close()
		_pipes.clear()
	pending = false
	_request = PackedByteArray()
	_buffer = PackedByteArray()
	_diagnostic = PackedByteArray()
	_sequence = 0
	_exited = false
