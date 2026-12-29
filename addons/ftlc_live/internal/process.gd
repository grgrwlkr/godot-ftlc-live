@tool
extends RefCounted
## Run one direct child at a time. No shell, no blocking OS.execute, no reader threads.

const MAX_OUTPUT := 2 * 1024 * 1024
const CHUNK := 32768
const READS_PER_TICK := 8

var _pipes: Dictionary = {}
var _stdout := PackedByteArray()
var _stderr := PackedByteArray()
var _deadline := 0


func start(path: String, args: PackedStringArray, timeout_ms: int) -> bool:
	if not _pipes.is_empty():
		return false
	_stdout.clear()
	_stderr.clear()
	_deadline = Time.get_ticks_msec() + timeout_ms
	_pipes = OS.execute_with_pipe(path, args, false)
	return not _pipes.is_empty()


func poll() -> Dictionary:
	if _pipes.is_empty():
		return {}
	var pid: int = _pipes.pid
	var running := OS.is_process_running(pid)
	var stdout_drained := _read(_pipes.stdio, _stdout)
	var stderr_drained := _read(_pipes.stderr, _stderr)
	if _stdout.size() + _stderr.size() > MAX_OUTPUT:
		cancel()
		return {"error": "Output exceeds 2 MiB."}
	if Time.get_ticks_msec() >= _deadline:
		cancel()
		return {"error": "Process timed out."}
	if running or not stdout_drained or not stderr_drained:
		return {}
	var result := {
		"code": OS.get_process_exit_code(pid),
		"out": _stdout.get_string_from_utf8(),
		"err": _stderr.get_string_from_utf8(),
	}
	_close()
	return result


func _read(pipe: FileAccess, buffer: PackedByteArray) -> bool:
	for _i in range(READS_PER_TICK):
		var part := pipe.get_buffer(CHUNK)
		if part.is_empty():
			return true
		buffer.append_array(part)
	return false


func cancel() -> void:
	if _pipes.is_empty():
		return
	var pid: int = _pipes.pid
	if OS.is_process_running(pid):
		OS.kill(pid)
	_close()


func _close() -> void:
	_pipes.stdio.close()
	_pipes.stderr.close()
	_pipes.clear()
	_stdout.clear()
	_stderr.clear()
