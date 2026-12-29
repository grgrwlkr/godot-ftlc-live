extends SceneTree

var demo: Node
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, why: String) -> void:
	if not ok:
		printerr("FAIL: ", why)
		quit(1)
		assert(ok, why)
	checks += 1


func save(path: String, source: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	check(file != null, "write demo fixture")
	file.store_string(source)
	file.close()


func until(predicate: Callable, why: String) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	check(predicate.call(), why + " " + demo.error)


func capture(name: String) -> void:
	var path := OS.get_environment("FTLC_MOTION_CAPTURE")
	if path.is_empty():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	check(
		root.get_texture().get_image().save_png(path.path_join(name + ".png")) == OK, "screenshot"
	)


func _run() -> void:
	check(
		(
			ProjectSettings.globalize_path("res://").trim_suffix("/")
			== OS.get_environment("FTLC_TEST_SANDBOX")
		),
		"private copy"
	)
	var packed: PackedScene = load("res://demo.tscn")
	demo = packed.instantiate()
	root.add_child(demo)
	await process_frame
	check(not demo.armed and demo.host.child_pid() == 0, "F5 waits for explicit Start")
	var file: String = demo.SOURCE
	var code := FileAccess.get_file_as_string(file)
	check("Speed, 2.0" in code, "expected demo version")
	await capture("stopped")
	demo.button.pressed.emit()
	await until(func(): return demo.angle > 0.9, "motion starts")
	var pid: int = demo.host.child_pid()
	await capture("motion")
	save(file, code.replace("Speed, 2.0", "Speed, missing"))
	await until(func(): return not demo.error.is_empty(), "surface compile error")
	check("missing" in demo.error and "motion.cpp:" in demo.error, "compact diagnostic")
	var kept: float = demo.angle
	await until(func(): return demo.angle > kept + 0.25, "continue during a failed build")
	check(demo.host.child_pid() == pid, "same working process")
	await capture("motion-error")
	kept = demo.angle
	save(file, code.replace("Speed, 2.0", "Speed, -3.0"))
	await until(func(): return demo.builds == 2, "activate fix")
	check(demo.angle >= kept and demo.error.is_empty(), "angle preserved")
	var switched: float = demo.angle
	await until(func(): return demo.angle < switched - 0.3, "reverse motion")
	check(demo.host.child_pid() != pid, "process replaced")
	check(demo.host.reuse_count() == 1, "new speed with a byte-identical build")
	await capture("reversed")
	demo.button.pressed.emit()
	check(not demo.armed and demo.host.child_pid() == 0, "explicit stop")
	print("PASS play ", checks, " checks")
	quit()
