@tool
extends EditorPlugin
## Measure real source saves and slider changes in an isolated graphical editor.

const CITY := "res://addons/ftlc_live/examples/city.cpp"
const ENTRY := "res://measure.cpp"

var panel
var session
var report: FileAccess
var folder := ""
var original := ""
var done := false
var error := ""
var compiling := 0
var running := 0
var gap_phase := 0
var previous := 0
var gap := 0
var submitted := 0
var applied := 0
var last_frame := {}
var recompiled := false
var measurements := 0


func _enter_tree() -> void:
	var root := OS.get_environment("FTLC_TEST_SANDBOX")
	if root.ends_with("/project with spaces") and ProjectSettings.globalize_path("res://").trim_suffix("/") == root:
		_run.call_deferred()


func _process(_delta: float) -> void:
	if previous:
		var now := Time.get_ticks_usec()
		if now - previous > gap:
			gap = now - previous
			gap_phase = session.phase
		previous = now


func _status(phase: int) -> void:
	if phase == session.Phase.COMPILING:
		compiling = Time.get_ticks_usec()
	elif phase == session.Phase.RUNNING:
		running = Time.get_ticks_usec()
	elif phase == session.Phase.WATCHING:
		submitted = Time.get_ticks_usec()


func _complete(frame: Dictionary, _ms: int, built: bool) -> void:
	applied = Time.get_ticks_usec()
	last_frame = frame
	recompiled = built
	done = true


func _fail(stage: String, message: String) -> void:
	error = stage + " " + message.left(180)
	done = true


func _run() -> void:
	for _i in 10:
		await get_tree().process_frame
	var plugin = get_tree().get_first_node_in_group("ftlc_live_editor")
	plugin.dock.make_visible()
	panel = plugin.workspace
	session = panel.session
	session.completed.connect(_complete)
	session.failed.connect(_fail)
	session.status_changed.connect(_status)
	folder = OS.get_environment("FTLC_CAPTURE_DIR")
	report = FileAccess.open(folder.path_join("samples.jsonl"), FileAccess.WRITE)
	original = FileAccess.get_file_as_string(CITY)
	var repeats := clampi(OS.get_environment("FTLC_BENCH_REPS").to_int(), 1, 100)
	if OS.get_environment("FTLC_BENCH_STARTUP") == "1":
		if not await _startup(repeats):
			_abort()
			return
		panel.stop()
		report.close()
		print("PASS startup updates=", measurements, " repetitions=", repeats)
		get_tree().quit(0)
		return
	var variants := ["once", "live"]
	var sizes := [1000, 10000, 100000]
	for rep in range(-1, repeats):
		for n in sizes:
			for variant in variants:
				if not await _case(variant, n, 8, 0, rep):
					_abort()
					return
			variants.reverse()
		sizes.reverse()
	# Compare identical colors with and without the adaptive material path.
	for glow in [0.0, 0.7]:
		for variant in ["text", "live"]:
			if not await _case(variant, 1000, 32, glow, 0):
				_abort()
				return
	if not await _case("live", 100000, 1024, 0, 0):
		_abort()
		return
	if not await _case("mixed", 100000, 8, 0, 0):
		_abort()
		return
	panel.stop()
	report.close()
	print("PASS benchmark updates=", measurements, " repetitions=", repeats)
	get_tree().quit(0)


# Each pair produces the same model. Changing an arithmetic coefficient
# creates a new executable. An FTLC_LIVE decimal only changes its input.
func _startup(repeats: int) -> bool:
	var offset := clampi(OS.get_environment("FTLC_BENCH_OFFSET").to_int(), 0, 100)
	var modes := ["logic", "value"]
	for rep in range(-1, repeats):
		var scale := float(50 + offset + rep) / 100.0
		for n in [1000, 10000, 100000]:
			for edit in modes:
				var code := original.replace("FTLC_LIVE(frame, BuildingCount, 10000)", str(n))
				code = code.replace("char **argv) {", "char **argv) {\n    std::fputs(\"ENTRY\\n\", stderr); std::fflush(stderr);")
				if edit == "logic":
					code = code.replace("0.25, 3.0, 0.05);", "0.25, 3.0, 0.05) * %.2f;" % scale)
				else:
					code = code.replace("Scale, 1.0)", "Scale, %.2f)" % scale)
				var row := {"mode": "live", "edit": edit, "objects": n, "colors": 8, "glow": 0, "repeat": rep}
				if not await _sample(row, "save", scale, code):
					return false
				if "ENTRY" not in last_frame.diagnostics or (edit == "logic" and session.reused_program):
					error = "missing entry marker or unexpected reuse for a new computation"
					return false
			modes.reverse()
	return true


func _case(mode: String, n: int, colors: int, glow: float, rep: int) -> bool:
	var scale := 1.0 + float((rep + 10) % 5) * 0.05
	var code := original.replace("BuildingCount, 10000)", "BuildingCount, %d)" % n)
	code = code.replace("PaletteSize, 8)", "PaletteSize, %d)" % colors)
	code = code.replace("Scale, 1.0)", "Scale, %.2f)" % scale)
	code = code.replace("Emission, 0.0)", "Emission, %.2f)" % glow)
	if mode == "mixed":
		code = code.replace("frame.box({x, h / 2, z}, {1.5, h, 1.5}, rgb, 0, glow);", """
        switch ((i / 8) % 10) {
        case 9: frame.sphere({x, h/2, z}, 0.75, rgb); break;
        case 8: frame.cylinder({x, 0, z}, {x, h, z}, 0.75, 0.5, rgb); break;
        case 7: frame.triangle({x-0.75, 0, z}, {x+0.75, 0, z}, {x, h, z}, rgb); break;
        default: frame.box({x, h/2, z}, {1.5, h, 1.5}, rgb, 0, glow); break;
        }
""")
	elif mode != "live":
		code = code.replace("return ftlc::serve(argc, argv, city);", "ftlc::Frame f(argc, argv); city(f); return f.finish();")
	if mode == "text":
		code = "#define FTLC_LIVE_TEXT\n" + code
	var row := {"mode": mode, "objects": n, "colors": colors, "glow": glow, "repeat": rep}
	if not await _sample(row, "save", scale, code):
		return false
	if rep == 0 and (mode != "once" or colors != 8):
		if not await _capture("%s-%d-%d-%.1f" % [mode, n, colors, glow]):
			return false
	var child: int = session._child.child_pid()
	if not await _sample(row, "slider", 1.5, ""):
		return false
	if mode in ["live", "mixed"] and (child <= 0 or child != session._child.child_pid()):
		error = "parameter process was replaced"
		return false
	return await _sample(row, "reset", scale, "")


func _sample(row: Dictionary, action: String, height: float, code: String) -> bool:
	for i in 3:
		await get_tree().process_frame
	done = false
	gap = 0
	var before: int = session.compile_count
	var start := Time.get_ticks_usec()
	if action == "save":
		var file := FileAccess.open(ENTRY, FileAccess.WRITE)
		file.store_string(code)
		file.close()
		start = Time.get_ticks_usec()
		if session.phase == session.Phase.STOPPED:
			panel.select_source(ENTRY)
			panel.start_button.pressed.emit()
	elif action == "slider":
		panel.controls["Height"].value = height
	else:
		panel._reset_controls()
	previous = start
	while not done and Time.get_ticks_usec() - start < 30000000:
		await get_tree().process_frame
	await get_tree().process_frame
	previous = 0
	if not done or not error.is_empty():
		if not done:
			error = "timeout"
		return false
	var group: Node3D = panel.preview._subject
	var instances := 0
	for node in group.get_children():
		instances += node.multimesh.instance_count
	var first: MultiMesh = group.get_child(0).multimesh
	var expected: int = 32 if row.mode == "mixed" else row.colors
	if row.mode == "live" and row.colors > 16:
		expected = 1
	if group.get_child_count() != expected:
		error = "unexpected batch count"
		return false
	if instances != row.objects or group.get_meta("shape_count") != instances or recompiled != (action == "save") or \
			session.compile_count - before != int(recompiled) or not is_equal_approx(first.get_instance_transform(0).basis.y.length(), height) or \
			not ("%.2fx" % height) in last_frame.text:
		error = "wrong geometry, revision or compile count"
		return false
	var result := row.duplicate()
	result.action = action
	result.total_us = applied - start
	result.wait_us = (compiling if recompiled else running) - start
	result.build_us = running - compiling if recompiled else 0
	result.run_us = submitted - running
	result.apply_us = applied - submitted
	result.gap_us = gap
	result.phase_after_gap = gap_phase
	result.groups = group.get_child_count()
	result.height = height
	result.reused = action == "save" and session.reused_program
	if action == "save":
		result.compiler_us = session.build_timing.total_us
		result.spawn_us = session.run_timing.spawn_us
		result.first_us = session.run_timing.first_us
		result.child_us = session.run_timing.total_us
	report.store_line(JSON.stringify(result))
	report.flush()
	measurements += 1
	return true


func _capture(label: String) -> bool:
	for _i in 5:
		await get_tree().process_frame
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	var viewport: SubViewport = panel.preview.viewport
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty() or image.save_png(folder.path_join(label + ".png")) != OK:
		error = "missing rendered image"
		return false
	print("VISUAL ", label, " draws=", viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE,
			Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME), " primitives=", viewport.get_render_info(
			Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME))
	return true


func _abort() -> void:
	print("FAIL: benchmark ", measurements, " ", error)
	panel.stop()
	get_tree().quit(1)
