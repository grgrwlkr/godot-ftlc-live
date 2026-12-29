@tool
extends EditorPlugin

const SOURCE := "res://addons/ftlc_live/examples/beacon.cpp"
var live
var view
var pid: int
var good := 0
var bad := 0
var last_frame := {}
var last_error := ""
var first_save_ms := 0
var last_ms := 0
var frame_counter := 0
var failed := false
var visual := false
var capture_dir := ""


func _enter_tree() -> void:
	var sandbox := OS.get_environment("FTLC_TEST_SANDBOX")
	if sandbox.is_empty():
		return
	if not sandbox.ends_with("/project with spaces") or ProjectSettings.globalize_path("res://").trim_suffix("/") != sandbox:
		_check(false, "invalid test project root")
		return
	visual = OS.get_environment("FTLC_VISUAL") == "1"
	capture_dir = OS.get_environment("FTLC_CAPTURE_DIR")
	_run.call_deferred()


func _process(_delta: float) -> void:
	frame_counter += 1


func _check(ok: bool, message: String) -> bool:
	if not ok:
		print("FAIL: ", message, "  ", last_error.left(360))
		failed = true
		get_tree().quit(1)
		return false
	print("CHECK ", message)
	return true


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_check(false, "fixture write " + path)
		return
	file.store_string(text)
	file.close()


func _until(condition: Callable, timeout_ms := 20000) -> bool:
	var limit := Time.get_ticks_msec() + timeout_ms
	while not condition.call():
		if failed or Time.get_ticks_msec() >= limit:
			return false
		await get_tree().process_frame
	return true


func _success(frame: Dictionary, ms: int, _built: bool) -> void:
	good += 1
	last_frame = frame
	last_ms = ms


func _failure(stage: String, detail: String) -> void:
	bad += 1
	last_error = stage + " " + detail
	print("CHECK rejected ", bad, " ", stage, " ", detail.get_slice("\n", 0).left(100))


# Godot forgets a child PID immediately after OS.kill(). Querying its status
# via OS.is_process_running() then emits an engine error even on success.
func _gone(child_pid: int) -> bool:
	var lines := []
	var code := OS.execute("/bin/ps", ["-p", str(child_pid), "-o", "pid="], lines)
	print("CHECK child status code=", code, " stdout=", str(lines).left(40))
	return code == 1 and str("".join(lines)).strip_edges().is_empty()


func _run() -> void:
	pid = OS.get_process_id()
	for _i in range(10):
		await get_tree().process_frame
	if not _check(await _until(func(): return not EditorInterface.get_resource_filesystem().is_scanning()), "editor ready"):
		return
	live = get_tree().get_first_node_in_group("ftlc_live_editor")
	if not _check(is_instance_valid(live), "plugin installed"):
		return
	view = live.workspace
	view.session.completed.connect(_success)
	view.session.failed.connect(_failure)
	EditorInterface.open_scene_from_path("res://demo.tscn")
	if not _check(await _until(func(): return EditorInterface.get_edited_scene_root() is Node3D), "3D scene open"):
		return
	live.dock.make_visible()
	await get_tree().process_frame
	if not _check(view.session.compile_count == 0 and view.session.phase == 0 and view.source.ends_with("beacon.cpp"), "no autorun on open"):
		return
	if visual:
		var dimensions := OS.get_environment("FTLC_WINDOW").split("x")
		if dimensions.size() == 2:
			get_tree().root.size = Vector2i(dimensions[0].to_int(), dimensions[1].to_int())
		await _capture("ready")
	if not visual:
		view._choose_source()
		if not _check(view._source_dialog.visible, "choose source dialog opens"):
			return
		view._source_dialog.hide()
		view._choose_compiler()
		if not _check(view._compiler_dialog.visible, "choose compiler dialog opens"):
			return
		view._compiler_dialog.hide()
	var original := FileAccess.get_file_as_string(SOURCE)
	view.start_button.pressed.emit()
	if not _check(await _until(func(): return good + bad > 0) and good == 1 and last_frame.count > 150, "start and render demo"):
		return
	if not _check(view.controls.size() == 3 and view.preview.visible and "4.60 m" in view.output.text, "controls and stdout"):
		return
	var old_zoom: float = view.preview._zoom
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	view.preview._gui_input(wheel)
	if not _check(view.preview._zoom < old_zoom, "camera responds"):
		return
	view.preview.reset_view()
	if visual:
		await _capture("beacon")
	var initial_id: int = view.preview._subject.get_instance_id()
	var first_child: int = view.session._child.child_pid()
	var first_program: String = view.session._binary
	var changed := original.replace("TowerHeight, 4.6", "TowerHeight, 6.2").replace("0xe64b38", "0x287bd8")
	var now := Time.get_ticks_msec()
	_write(SOURCE, changed)
	if not _check(await _until(func(): return good == 2 or bad > 0) and "6.20 m" in view.output.text and view.preview._subject.get_instance_id() != initial_id, "external .cpp save applies new geometry"):
		return
	first_save_ms = Time.get_ticks_msec() - now
	var paints := []
	for batch in last_frame.batches:
		paints.append(batch.rgb)
	if not _check(view.session.reused_program and view.session._binary == first_program and
			view.session._child.child_pid() != first_child and paints.has(0x287bd8) and not paints.has(0xe64b38) and
			not view.output.text.contains("FTLC-Live/value/1"), "identical executable, fresh process and updated RGB"):
		return
	print("CHECK end_to_end_save_ms=", first_save_ms, " compile_run_ms=", last_ms, " pid=", pid)
	if visual:
		await _capture("changed")
	var repeats := clampi(OS.get_environment("FTLC_SAMPLE_COUNT").to_int(), 0, 25)
	if repeats > 0:
		await _measure_saves(changed, repeats)
		_finish("visual" if visual else "editor")
		return
	var builds: int = view.session.compile_count
	var beacon_pid: int = view.session._child._pipes.pid
	view.controls["Pines"].value = 5
	if not _check(await _until(func(): return good == 3) and view.session.compile_count == builds and "5 pines" in view.output.text, "adjust parameter without compilation"):
		return
	view._reset_controls()
	if not _check(await _until(func(): return good == 4) and "11 pines" in view.output.text, "restore parameter defaults"):
		return
	if not _check(view.session._child._pipes.get("pid") == beacon_pid and view.session._child.reusable(), "beacon reuses one child for slider and reset"):
		return
	var last_id: int = view.preview._subject.get_instance_id()
	_write(SOURCE, changed.replace("TowerHeight, 6.2", "TowerHeight, missing_height"))
	if not _check(await _until(func(): return bad > 0) and "missing_height" in view.output.text.get_slice("\n", 0) and
			not view.output.text.contains("FTLC-Live/value/1") and view.preview._subject.get_instance_id() == last_id,
			"diagnostic first with previous scene intact"):
		return
	if not _check(_gone(beacon_pid), "source edit terminates the old parameter process"):
		return
	if visual:
		await _capture("error")
	_write(SOURCE, original)
	if not _check(await _until(func(): return good == 5) and "4.60 m" in view.output.text and bad == 1, "self-recovery after a syntax error"):
		return
	if not _check(view.session._binary == first_program and "0xe64b38" in view.session._source_args,
			"restored source values override the previous revision"):
		return
	var root := EditorInterface.get_edited_scene_root()
	view.mirror.button_pressed = true
	if not _check(is_instance_valid(view.preview._overlay) and view.preview._overlay.get_parent() == root and view.preview._overlay.owner == null, "temporary 3D overlay"):
		return
	var packed := PackedScene.new()
	if not _check(packed.pack(root) == OK and packed.get_state().get_node_count() == 1, "packed scene excludes overlay"):
		return
	if visual:
		if not await _compare_beacon(original):
			return
		if not await _visual_city():
			return
		_finish("visual")
		return
	var overlay_id: int = view.preview._overlay.get_instance_id()
	view.controls["Pines"].value = 3
	if not _check(await _until(func(): return good == 6) and view.preview._overlay.get_instance_id() != overlay_id, "live scene overlay replaced"):
		return
	_write("res://other.tscn", "[gd_scene format=3]\n[node name=\"Other\" type=\"Node3D\"]\n")
	EditorInterface.open_scene_from_path("res://other.tscn")
	if not _check(await _until(func(): return not is_instance_valid(view.preview._overlay) and not view.mirror.button_pressed), "scene switch removes overlay"):
		return
	view.start_button.pressed.emit()
	if not _check(not is_instance_valid(view.preview._overlay), "stop removes overlay"):
		return
	var source := "res://test source.cpp"
	var header := "res://test data.hpp"
	_write(header, "#define AMOUNT 141\n")
	_write(source, "#include \"test data.hpp\"\n#include <stdio.h>\nint main(){printf(\"%d\",AMOUNT);}\n")
	view.select_source(source)
	view.start_button.pressed.emit()
	if not _check(await _until(func(): return good == 7) and last_frame.text == "141" and not view.preview.visible, "plain C++ and paths with spaces"):
		return
	_write(header, "#define AMOUNT 142\n")
	_write(header, "#define AMOUNT 143\n")
	if not _check(await _until(func(): return good == 8) and last_frame.text == "143", "header watch and latest save wins"):
		return
	_write(source, "int main(){return 9;}")
	if not _check(await _until(func(): return bad == 2) and "Exit 9" in last_error, "nonzero exit rejected"):
		return
	_write(source, "#include <stdio.h>\nint main(){puts(\"@ftlc 1\");}")
	if not _check(await _until(func(): return bad == 3) and "Incomplete frame" in last_error, "truncated output rejected"):
		return
	_write(source, "#include <stdio.h>\nint main(){for(int i=0;i<300000;++i) puts(\"123456789012\");}")
	if not _check(await _until(func(): return bad == 4) and "2 MiB" in last_error, "large output stopped"):
		return
	view.session.run_timeout_ms = 850
	_write(source, "int main(){volatile int wait = 1; while(wait){} return 0;}")
	if not _check(await _until(func(): return view.session.phase == view.session.Phase.RUNNING), "slow program started"):
		return
	var tick := frame_counter
	if not _check(await _until(func(): return bad == 5) and "timed out" in last_error and frame_counter > tick + 2, "timeout while editor processes frames"):
		return
	view.session.run_timeout_ms = 10000
	_write(source, "int main(){volatile int wait = 2; while(wait){} return 0;}")
	if not _check(await _until(func(): return view.session.phase == view.session.Phase.RUNNING and view.session._child.child_pid() > 0), "start stale preview"):
		return
	var child_pid: int = view.session._child.child_pid()
	_write(source, "#include <stdio.h>\nint main(){puts(\"latest\");}\n")
	var replaced := await _until(func(): return good >= 9 or bad > 5)
	print("CHECK replacement state ", good, " ", bad, " ", last_frame.text.left(40))
	if not _check(replaced and good == 9 and bad == 5 and last_frame.text == "latest" and _gone(child_pid), "save cancels stale process"):
		return
	DirAccess.remove_absolute(source)
	if not _check(await _until(func(): return bad == 6) and "missing" in last_error, "source removal reported"):
		return
	_write(source, "#include <stdio.h>\nint main(){puts(\"back\");}")
	if not _check(await _until(func(): return good == 10) and last_frame.text == "back", "source restoration detected"):
		return
	view.stop()
	_write(source, "#include \"missing.hpp\"\n#include <stdio.h>\nint main(){puts(TEXT);}")
	var runs_before: int = view.session.compile_count
	for _i in range(12):
		await get_tree().process_frame
	if not _check(runs_before == view.session.compile_count, "paused session ignores changes"):
		return
	view.start_button.pressed.emit()
	if not _check(await _until(func(): return bad == 7) and "missing.hpp" in last_error, "first compile lacks header"):
		return
	_write("res://missing.hpp", "#include \"new.hpp\"\n")
	if not _check(await _until(func(): return bad == 8) and "new.hpp" in last_error, "watch follows a nested missing header"):
		return
	_write("res://new.hpp", "#define TEXT \"fixed via header\"\n")
	if not _check(await _until(func(): return good == 11) and last_frame.text == "fixed via header", "first compile recovers from header-only edit"):
		return
	if not await _large_scene(source):
		return
	if not await _parameter_failure(source):
		return
	if not await _edits(source):
		return
	_write(source, "int main(){volatile int wait = 3; while(wait){} return 0;}")
	if not _check(await _until(func(): return view.session.phase == view.session.Phase.RUNNING and view.session._child.child_pid() > 0), "shutdown during execution"):
		return
	var work: String = view.session._workspace
	var running: int = view.session._child.child_pid()
	EditorInterface.set_plugin_enabled("ftlc_live", false)
	await get_tree().process_frame
	if not _check(_gone(running) and not DirAccess.dir_exists_absolute(work) and not is_instance_valid(live), "plugin disable has no process or cache left"):
		return
	_finish("editor")


func _edits(source: String) -> bool:
	var declaration := """
#include <ftlc_live.hpp>
#include "settings.hpp"
int main(int argc, char **argv) {
    ftlc::Frame f(argc, argv);
    const auto h = HEIGHT(f);
    const auto size = h * 2.0;
    f.box({0,0,0}, {1,size,1}, 0x42aabb);
    std::printf("size=%.2f\\n", size);
    return f.finish();
}
"""
	var header := "res://settings.hpp"
	_write(header, "#define HEIGHT(f) FTLC_LIVE(f, TestHeight, 1.25)\n")
	_write(source, declaration)
	if not _check(await _until(func(): return good >= 20 or bad > 12) and good == 20 and "size=2.50" in last_frame.text,
			"one-shot value supplied by an included header"):
		return false
	var original_program: String = view.session._binary
	var builds: int = view.session.compile_count
	_write(header, "#define HEIGHT(f) FTLC_LIVE(f, TestHeight, 2.50)\n")
	if not _check(await _until(func(): return good >= 21 or bad > 12) and good == 21 and "size=5.00" in last_frame.text and
			view.session.reused_program and view.session.compile_count == builds + 1, "header-only edit rechecks build and updates value"):
		return false
	_write(source, declaration.replace("h * 2.0", "h + 2.0"))
	if not _check(await _until(func(): return good >= 22 or bad > 12) and good == 22 and "size=4.50" in last_frame.text and
			not view.session.reused_program and view.session._binary != original_program, "changed calculation uses a new program"):
		return false
	_write(source, declaration)
	if not _check(await _until(func(): return good >= 23 or bad > 12) and good == 23 and "size=5.00" in last_frame.text and
			view.session._binary == original_program and view.session.reused_program, "undo restores the matching image"):
		return false
	var last_id: int = view.preview._subject.get_instance_id()
	_write(header, "#define HEIGHT(f) FTLC_LIVE(f, TestHeight, 3.0 + 1.0)\n")
	if not _check(await _until(func(): return bad >= 13 or good > 23) and good == 23 and "FTLC_LIVE" in last_error and
			view.preview._subject.get_instance_id() == last_id, "expressions in value slots fail without showing stale values"):
		return false
	_write(header, "#define HEIGHT(f) FTLC_LIVE(f, TestHeight, 1.75)\n")
	return _check(await _until(func(): return good >= 24 or bad > 13) and good == 24 and "size=3.50" in last_frame.text,
			"recover after invalid source input")


func _compare_beacon(code: String) -> bool:
	var center: Vector3 = view.preview._center
	var span: Vector2 = view.preview._fit_span
	var batches := _transforms()
	_write(SOURCE, "#define FTLC_LIVE_TEXT\n" + code)
	if not _check(await _until(func(): return good >= 6 or bad > 1) and good == 6 and not last_frame.has("batches"),
			"reference beacon uses text mode"):
		return false
	var legacy := _transforms()
	if not _check(center.distance_to(view.preview._center) < 0.0001 and span.distance_to(view.preview._fit_span) < 0.0001,
			"packed framing agrees with Godot's per-instance projection"):
		return false
	var count := 0
	for key in batches:
		if not _check_group(legacy.get(key, []), batches[key]):
			return _check(false, "transform mismatch for " + str(key))
		count += batches[key].size()
	await _capture("beacon-text")
	return _check(count == last_frame.count and batches.size() == legacy.size(), "matched every lighthouse transform and material")


func _visual_city() -> bool:
	view.select_source("res://addons/ftlc_live/examples/city.cpp")
	view.start_button.pressed.emit()
	if not _check(await _until(func(): return good >= 7 or bad > 1) and good == 7 and last_frame.count == 10000,
			"open the city from the example directory"):
		return false
	await _capture("city")
	view.controls["Objects"].value = 100000
	if not _check(await _until(func(): return good >= 8 or bad > 1) and good == 8 and last_frame.count == 100000,
			"city object count slider reaches 100000"):
		return false
	await _capture("city-large")
	view.controls["Colors"].value = 1024
	if not _check(await _until(func(): return good >= 9 or bad > 1) and good == 9 and
			view.preview._subject.get_child_count() == 1, "one multimesh at 1024 colors"):
		return false
	await _capture("city-palette")
	return true


func _transforms() -> Dictionary:
	var result := {}
	for node in view.preview._subject.get_children():
		var data: MultiMesh = node.multimesh
		var mat: StandardMaterial3D = node.material_override
		var key := [data.mesh.get_class(), mat.albedo_color, mat.emission_enabled, mat.emission_energy_multiplier]
		if data.mesh is CylinderMesh:
			key.append(snappedf(data.mesh.bottom_radius, 0.00001))
			key.append(snappedf(data.mesh.top_radius, 0.00001))
		if not result.has(key):
			result[key] = []
		for i in data.instance_count:
			result[key].append(data.get_instance_transform(i))
	return result


func _check_group(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not a[i].is_equal_approx(b[i]):
			return false
	return true


func _parameter_failure(source: String) -> bool:
	var example := """
#include <ftlc_live.hpp>
void draw(ftlc::Frame &frame) {
    if (frame.slider("Busy", 0, 0, 1, 1) > 0) {
        volatile int running = 1;
        while (running) {}
    }
    frame.sphere({0,0,0}, 1, 0xff7722);
}
int main(int argc, char **argv) { return ftlc::serve(argc, argv, draw); }
"""
	_write(source, example)
	if not _check(await _until(func(): return good >= 19 or bad > 10) and good == 19, "start reusable timeout fixture"):
		return false
	var child: int = view.session._child.child_pid()
	var previous: int = view.preview._subject.get_instance_id()
	view.session.run_timeout_ms = 500
	view.controls["Busy"].value = 1
	if not _check(await _until(func(): return bad >= 11) and "timed out" in last_error and _gone(child) and
			view.preview._subject.get_instance_id() == previous, "stalled callback is killed and the model is retained"):
		return false
	view.session.run_timeout_ms = 5000
	_write(source, '#include <ftlc_live.hpp>\nint main(){ftlc::Frame f; if(f.finish()) return 1; return 23;}')
	if not _check(await _until(func(): return bad >= 12 or good > 19) and good == 19 and "Exit 23" in last_error and
			view.preview._subject.get_instance_id() == previous, "complete one-shot result requires successful exit"):
		return false
	return true


func _large_scene(source: String) -> bool:
	var city := FileAccess.get_file_as_string("res://addons/ftlc_live/examples/city.cpp")
	_write(source, city)
	if not _check(await _until(func(): return good >= 12 or bad > 8) and good == 12 and
			last_frame.count == 10000 and view.preview._subject.get_child_count() == 8, "city starts at 10000 boxes"):
		return false
	var child_pid: int = view.session._child._pipes.pid
	var builds: int = view.session.compile_count
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	drag.relative = Vector2(30, 10)
	view.preview._gui_input(drag)
	var yaw: float = view.preview._yaw
	view.controls["Objects"].value = 100000
	if not _check(await _until(func(): return good >= 13 or bad > 8) and good == 13 and last_frame.count == 100000 and
			view.preview._yaw == yaw and not view.preview._auto_frame, "100000 shapes preserve the user's orbit"):
		return false
	view.preview.reset_view()
	if not _check(view.preview._center == last_frame.center and view.preview._fit_span == last_frame.span,
			"frame reset takes the prepared camera extents"):
		return false
	view.controls["Colors"].value = 1024
	if not _check(await _until(func(): return view.session.phase == view.session.Phase.RUNNING), "large update in flight"):
		return false
	view.controls["Height"].value = 1.25
	view.controls["Height"].value = 1.5
	if not _check(await _until(func(): return good >= 14 or bad > 8) and good == 14 and
			"1.50x" in last_frame.text and view.preview._subject.get_child_count() == 1, "coalesced updates apply only the latest state"):
		return false
	var data: MultiMesh = view.preview._subject.get_child(0).multimesh
	if not _check(data.use_colors and data.instance_count == 100000 and view.session.compile_count == builds and
			view.session._child._pipes.get("pid") == child_pid, "100000 instances in one batch without recompile or respawn"):
		return false
	var last_id: int = view.preview._subject.get_instance_id()
	_write(source, '#include <cstdio>\nint main(){std::puts("@ftlc 2"); std::putchar(0); std::fputs("FTL2", stdout); return 0;}')
	if not _check(await _until(func(): return bad >= 9) and "Incomplete packed header" in last_error and
			last_id == view.preview._subject.get_instance_id(), "truncated packed result retains the last large preview"):
		return false
	_write(source, city.replace("i < count;", "i <= 100000;"))
	if not _check(await _until(func(): return bad >= 10) and "100000 shapes" in last_error and
			last_id == view.preview._subject.get_instance_id(), "oversized scene is rejected without replacing the preview"):
		return false
	_write(source, "#define FTLC_LIVE_TEXT\n" + FileAccess.get_file_as_string("res://addons/ftlc_live/examples/hello.cpp"))
	if not _check(await _until(func(): return good >= 15 or bad > 10) and good == 15 and
			last_frame.shapes.size() == 2 and not view.session._child.reusable(), "legacy text still renders and exits"):
		return false
	_write(source, FileAccess.get_file_as_string("res://addons/ftlc_live/examples/hello.cpp"))
	if not _check(await _until(func(): return good >= 16 or bad > 10) and good == 16 and
			last_frame.count == 2 and last_frame.has("batches") and view.session._child._pipes.is_empty(), "normal Frame waits for one-shot exit"):
		return false
	_write(source, city)
	if not _check(await _until(func(): return good >= 17 or bad > 10) and good == 17 and
			view.session._child.reusable(), "large demo recovers in the same editor"):
		return false
	child_pid = view.session._child._pipes.pid
	view.stop()
	if not _check(_gone(child_pid), "Stop closes an idle parameter process"):
		return false
	_write(source, "int main(){return 0;}")
	view.start_button.pressed.emit()
	if not _check(await _until(func(): return good >= 18 or bad > 10) and good == 18, "restart after live mode"):
		return false
	return true


func _measure_saves(contents: String, repeats: int) -> void:
	var samples := []
	for i in range(repeats):
		var target := good + 1
		var new_height := 4.13 + i * 0.11
		var edit := contents.replace("TowerHeight, 6.2", "TowerHeight, %.2f" % new_height)
		var start := Time.get_ticks_msec()
		_write(SOURCE, edit)
		if not _check(await _until(func(): return good >= target or bad > 0) and bad == 0 and ("%.2f m" % new_height) in view.output.text, "sample %d" % i):
			return
		samples.append(Time.get_ticks_msec() - start)
	print("CHECK save_to_preview_ms=", samples)


func _capture(label: String) -> void:
	for _i in range(8):
		await get_tree().process_frame
	# macOS may stop presenting when a test window is outside the display.
	RenderingServer.force_draw(false)
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	var shot: Image = view.get_viewport().get_texture().get_image()
	var area := Rect2i(view.get_global_rect()).intersection(Rect2i(Vector2i.ZERO, shot.get_size()))
	if not _check(area.size.x > 250 and area.size.y > 160 and view.is_visible_in_tree(), "visible plugin workspace"):
		return
	var crop := shot.get_region(area)
	if crop.get_width() > 1600:
		crop.resize(1600, roundi(1600.0 * crop.get_height() / crop.get_width()), Image.INTERPOLATE_LANCZOS)
	var err := crop.save_png(capture_dir.path_join(label + ".png"))
	print("VISUAL ", label, " ", crop.get_size(), " status=", err)
	if err != OK:
		_check(false, "failed screenshot")


func _finish(mode: String) -> void:
	if not failed and pid == OS.get_process_id():
		print("PASS ", mode, " successes=", good, " expected_errors=", bad, " same_pid=", pid)
		get_tree().quit(0)
	else:
		get_tree().quit(1)
