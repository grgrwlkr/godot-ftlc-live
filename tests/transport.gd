extends SceneTree
## Real native children behind a pipe with a deterministic 512-byte capacity.
const Channel := preload("res://addons/ftlc_live/internal/step_channel.gd")
const Child := preload("res://addons/ftlc_live/internal/process.gd")
var channel := Channel.new()
var preview := Child.new()
var checks := 0
var failed := false


class SmallPipe:
	var stream: FileAccess
	var accepted := PackedByteArray()
	var refusals := 0
	var stalled := false
	var busy := true

	func _init(file: FileAccess) -> void:
		stream = file

	func store_buffer(data: PackedByteArray) -> bool:
		if busy or stalled:
			busy = false
			refusals += 1
			return false
		var part := data.slice(0, 512)
		if not stream.store_buffer(part):
			return false
		accepted.append_array(part)
		busy = true
		return part.size() == data.size()

	func get_buffer(size: int) -> PackedByteArray:
		return stream.get_buffer(size)

	func close() -> void:
		stream.close()


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	if not ok and not failed:
		failed = true
		printerr("FAIL: ", label)
	checks += 1


func read_result(process: RefCounted) -> Dictionary:
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		var result: Dictionary = process.poll()
		if not result.is_empty():
			return result
		await process_frame
	return {"error": "No result before test deadline."}


func _run() -> void:
	var folder := OS.get_environment("FTLC_FIXTURES")
	check(folder.is_absolute_path(), "private fixtures")
	var echo := folder.path_join("steps")
	check(channel.start(echo, [], "ok", 2000), "launch echo")
	check((await read_result(channel)).get("line") == "ok", "probe")
	var pipe := SmallPipe.new(channel._pipes.stdio)
	channel._pipes.stdio = pipe
	var sequence := 0
	for payload in ["a".repeat(509), "b".repeat(510), "c".repeat(603),
			"d".repeat(509) + "é".repeat(1787) + "!", "next"]:
		sequence += 1
		pipe.accepted.clear()
		check(channel.send(payload, 2000), "queue bounded request")
		check(not channel.send("overlap", 2000), "one request while draining")
		var reply := await read_result(channel)
		check(reply.get("line") == payload, "exact echo %d: %s" % [sequence, reply.get("error", "")])
		check(pipe.accepted == ("%d %s\n" % [sequence, payload]).to_utf8_buffer(),
				"no duplicate prefix or bytes")
		if failed:
			channel.stop()
			quit(1)
			return
	check(pipe.refusals >= 10, "stalls before and between chunks")
	check(not channel.send("é".repeat(2043), 2000), "UTF-8 byte limit")
	pipe.stalled = true
	check(channel.send("stalled", 25), "queue stalled request")
	var timeout := await read_result(channel)
	check("timed out" in timeout.get("error", ""), "writes share the step deadline")
	channel.stop()
	check(not channel.pending and not channel.send("late", 1000), "stop outstanding write")
	check(channel.start(echo, [], "reject", 2000), "launch rejecting worker")
	var rejected := await read_result(channel)
	check("code 1" in rejected.get("error", "") and "Rejected fixture" in rejected.error,
			"distinguish exit from blocked write, preserve stderr")
	channel.stop()
	# The actual C++ line reader must accept a maximum-sized request too.
	check(channel.start(folder.path_join("motion"), [], "0 0.5", 2000), "launch FTLC program")
	check((await read_result(channel)).get("line") == "1", "FTLC probe")
	check(channel.send("0".repeat(4079) + "1 0.5", 2000), "maximum FTLC request")
	check((await read_result(channel)).get("line") == "2", "full native line")
	channel.stop()
	check(preview.start(folder.path_join("packed"), [], 2500, true), "start packed preview")
	check((await read_result(preview)).get("live", false), "interactive preview")
	var args := PackedStringArray()
	for i in 15:
		args.append("ExampleLongParameterNameForTesting%d" % i)
		args.append("0.12345678")
	args.append_array(["Height", "1.5"])
	check(" ".join(args).length() > 512, "last control beyond first chunk")
	check(preview.request(args, 2000), "queue slider request")
	var frame := await read_result(preview)
	check(frame.get("live", false) and frame.frame.controls.Height[0] == 1.5, "apply last control")
	check(preview.request(args, 2000), "queue cancelled slider request")
	preview.cancel()
	check(preview.child_pid() == 0, "cancel pending preview")
	if not failed:
		print("PASS transport ", checks)
	quit(1 if failed else 0)
