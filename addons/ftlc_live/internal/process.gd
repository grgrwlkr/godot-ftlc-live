@tool
extends RefCounted
## The reader launches one direct child and owns both nonblocking pipes until
## it joins. Only an idle parameter process accepts writes from the editor.

const Wire := preload("packed_frame.gd")
const PipeWriter := preload("pipe_writer.gd")
const CHUNK := 65536
const BURST := 8

var _pipes: Dictionary = {}
var _launch_lock := Mutex.new()
var _reader: Thread
var _stop: Semaphore
var _sequence := 0
var _waiting := false
var _request := PackedByteArray()


func start(path: String, args: PackedStringArray, timeout_ms: int, preview := false,
		on_build := Callable(), prepare := Callable()) -> bool:
	if _reader != null or not _pipes.is_empty() or path.is_empty():
		return false
	_sequence = 0
	return _begin(timeout_ms, preview, path, args, on_build, prepare)


func child_pid() -> int:
	_launch_lock.lock()
	var pid: int = _pipes.get("pid", 0)
	_launch_lock.unlock()
	return pid


func reusable() -> bool:
	return _waiting


func request(args: PackedStringArray, timeout_ms: int) -> bool:
	if not _waiting or args.size() > 64 or args.size() % 2 or not OS.is_process_running(_pipes.pid):
		cancel()
		return false
	_sequence += 1
	var line := "@next %d" % _sequence
	for value in args:
		if value.is_empty() or value.contains(" ") or value.contains("\n") or value.contains("\r"):
			cancel()
			return false
		line += " " + value
	_request = (line + "\n").to_utf8_buffer()
	if _request.size() >= 4096:
		cancel()
		return false
	return _begin(timeout_ms, true)


func _begin(timeout_ms: int, preview: bool, path := "", args := PackedStringArray(),
		on_build := Callable(), prepare := Callable()) -> bool:
	_waiting = false
	_stop = Semaphore.new()
	_reader = Thread.new()
	var deadline := Time.get_ticks_msec() + timeout_ms
	if _reader.start(_execute.bind(path, args, deadline, preview, on_build, prepare)) != OK:
		_reader = null
		cancel()
		return false
	return true


func _execute(path: String, args: PackedStringArray, deadline: int, preview: bool,
		on_build: Callable, prepare: Callable) -> Dictionary:
	if _stop.try_wait():
		return {}
	if prepare.is_valid():
		var problem: Dictionary = prepare.call()
		if not problem.is_empty() or _stop.try_wait():
			return problem
	var start := Time.get_ticks_usec()
	if not path.is_empty():
		# Spawning a newly built executable can take a full frame or longer.
		var opened := OS.execute_with_pipe(path, args, false)
		if opened.is_empty():
			return {"error": "Cannot launch the preview." if preview else "Cannot launch FTLC. Check its path and permissions."}
		_launch_lock.lock()
		_pipes = opened
		_launch_lock.unlock()
	var timing := {"started": start, "spawn_us": Time.get_ticks_usec() - start, "first_us": -1}
	var result := _receive(_pipes, _stop, deadline, preview, _sequence, timing, _request)
	if on_build.is_valid() and result.get("code", -1) == 0:
		result["program"] = on_build.call()
	timing["total_us"] = Time.get_ticks_usec() - start
	timing.erase("started")
	result["timing"] = timing
	return result


func poll() -> Dictionary:
	if _reader == null or _reader.is_alive():
		return {}
	var result: Dictionary = _reader.wait_to_finish()
	_reader = null
	if result.get("live", false):
		_waiting = true
	else:
		_close(result.has("error"))
	return result


func idle_failed() -> bool:
	if not _waiting or OS.is_process_running(_pipes.pid):
		return false
	_close(false)
	return true


func cancel() -> void:
	if _reader != null:
		_stop.post()
		_reader.wait_to_finish()
		_reader = null
	_close(true)


func _close(terminate: bool) -> void:
	_waiting = false
	_request = PackedByteArray()
	if _pipes.is_empty():
		return
	if terminate and OS.is_process_running(_pipes.pid):
		OS.kill(_pipes.pid)
	_pipes.stdio.close()
	_pipes.stderr.close()
	_pipes.clear()


static func _receive(pipes: Dictionary, stop: Semaphore, deadline: int, preview: bool, sequence: int,
		timing: Dictionary, request: PackedByteArray) -> Dictionary:
	var out := PackedByteArray()
	var err := PackedByteArray()
	var written := 0
	var offset := 0
	var info := {}
	var pid: int = pipes.pid
	while true:
		if stop.try_wait():
			return {}
		if Time.get_ticks_msec() >= deadline:
			return {"error": "Process timed out."}
		# Check liveness before draining so an exit between reads cannot drop
		# the child's final bytes. Bound each burst to service stderr as well.
		var running := OS.is_process_running(pid)
		if running and written < request.size():
			written = PipeWriter.advance(pipes.stdio, request, written)
			if written < 0:
				return {"error": "Cannot write the parameter request."}
		var before := out.size()
		var before_err := err.size()
		var drained := _read(pipes.stdio, out)
		var err_drained := _read(pipes.stderr, err)
		if not out.is_empty() and written < request.size():
			return {"error": "Preview response before request completion."}
		if timing.first_us < 0 and (not out.is_empty() or not err.is_empty()):
			timing.first_us = Time.get_ticks_usec() - timing.started
		if preview and not offset and out.size() > before:
			offset = out.find(0, before) + 1
		var prefix := offset - 1 if offset else out.size()
		if prefix + err.size() > Wire.MAX_TEXT:
			return {"error": "Output exceeds 2 MiB."}
		if offset and out.size() - offset > Wire.MAX_BINARY:
			return {"error": "Packed output exceeds the byte budget."}
		if offset and info.is_empty() and out.size() - offset >= Wire.HEADER:
			info = Wire.envelope(out, offset, sequence)
			if info.has("error"):
				return info
		if not info.is_empty() and out.size() > info.end:
			return {"error": "Unexpected bytes after packed frame."}
		if drained and err_drained:
			if not running:
				var code := OS.get_process_exit_code(pid)
				if code != 0 or not preview:
					# Never decode a binary payload as diagnostic text.
					return {"code": code, "out": out.slice(0, prefix).get_string_from_utf8(),
						"err": err.get_string_from_utf8()}
				if sequence > 0 or info.get("live", false):
					return {"error": "Parameter process exited before the next request."}
				break
			if info.get("live", false) and out.size() == info.end:
				break
		if before == out.size() and before_err == err.size():
			OS.delay_usec(1000)
	var frame := Wire.decode(out, sequence)
	if frame.has("error"):
		return {"error": frame.error, "stage": "Preview"}
	return {"code": 0, "frame": frame, "live": frame.get("live", false), "err": err.get_string_from_utf8()}


static func _read(pipe: FileAccess, buffer: PackedByteArray) -> bool:
	for _i in BURST:
		var part := pipe.get_buffer(CHUNK)
		if part.is_empty():
			return true
		buffer.append_array(part)
	return false
