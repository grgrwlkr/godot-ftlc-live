extends SceneTree
const Protocol := preload("res://addons/ftlc_live/internal/protocol.gd")
const Geometry := preload("res://addons/ftlc_live/internal/geometry.gd")
const Watcher := preload("res://addons/ftlc_live/internal/watcher.gd")
const ProgramCache := preload("res://addons/ftlc_live/internal/program_cache.gd")
var total := 0
var failures := 0


func _initialize() -> void:
	var body := "@ftlc 1\n@slider Height 2 1 5 0.5\n@box 0 1 0 1 2 1 255 0 0\n@end 1\n"
	var frame := Protocol.parse("first\n" + body + "last\n")
	check(frame.get("text") == "first\nlast", "text around geometry")
	check(frame.get("controls", {}).has("Height"), "named control")
	check(frame.get("shapes", []).size() == 1 and frame.geometry, "full frame")
	check(Protocol.parse("hello\n").text == "hello", "stdout only")
	check(Protocol.parse("@status foo\n").text == "@status foo", "ordinary programs may print @")
	check(not Protocol.parse("").geometry, "empty program")
	check(not Protocol.parse("@ftlc 1\n@end 0").has("error"), "valid empty frame")
	for bad in [
		body.replace("@end 1", ""), body.replace("@end 1", "@end 0"), body + body,
		body.replace("255", "-1"), body.replace("255", "16777216"), body.replace("255", "3.14"),
		body.replace("1 2 1", "1 0 1"), body.replace("1 2 1", "1 inf 1"),
		body.replace("1 2 1", "1 1e999 1"), body.replace("@box", "@invoke"),
		body.replace("Height", "a/b"), body.replace("0.5", "-1"), body.replace("2 1 5", "6 1 5"),
		body.replace("@box", "@slider Height 1 1 5 1\n@box"), "@ftlc 2\n@end 0",
		"@ftlc 1\n@cylinder 0 0 0 0 0 0 1 1 0 0\n@end 1",
		"@ftlc 1\n@triangle 0 0 0 1 1 1 2 2 2 0 0\n@end 1",
		"@ftlc 1\n@sphere 0 0 0 1 0 200\n@end 1",
		"@ftlc 1\n" + "@sphere 0 0 0 1 0 0\n".repeat(4097) + "@end 4097",
	]:
		check(Protocol.parse(bad).has("error"), "reject malformed or excessive frame")
	var obj := Geometry.build(frame.shapes)
	var bounds: AABB = obj.get_meta("preview_bounds")
	check(bounds.size.is_equal_approx(Vector3(1, 2, 1)), "box dimensions")
	check(bounds.get_center().is_equal_approx(Vector3(0, 1, 0)), "box center")
	check(obj.get_child(0).material_override.albedo_color.to_html(false) == "0000ff", "sRGB color")
	obj.free()
	var paths := Watcher.parse_make_paths(" one\\ two.cpp \\\n dir/header.hpp next\\#file.h a$$b.h\n")
	check(paths == PackedStringArray(["one two.cpp", "dir/header.hpp", "next#file.h", "a$b.h"]), "makefile escaping")
	_test_values()
	_test_images()
	if failures == 0:
		print("PASS unit ", total)
	quit(0 if failures == 0 else 1)


func _test_values() -> void:
	var note := "project with spaces/test.cpp:20:1" + ProgramCache.VALUE_NOTE
	var valid := note + "Count 123'\n" + note + "Scale -1.5e+1'\n" + note + "Tint 0xFFCC00'\n"
	var parsed := ProgramCache.read_values("keep this warning\n" + valid)
	check(parsed.args == PackedStringArray(["@Count", "123", "@Scale", "-1.5e+1", "@Tint", "0xFFCC00"]), "source values survive compiler notes")
	check(parsed.warnings == "keep this warning", "unrelated diagnostics preserved")
	check(ProgramCache.read_values(valid + "real error\n", false).warnings == "real error", "error location is visible first")
	for bad in ["_x 1", "a/b 1", "x 2+2", "x -1.2.3", "x 08", "x 0x1234567", "x nan", "x inf", "x 1 2", "x 1e"]:
		check(ProgramCache.read_values(note + bad + "'").has("error"), "reject malformed source input")
	check(ProgramCache.read_values(valid + valid).has("error"), "reject repeated input")
	var many := ""
	for n in 16:
		many += note + "N%d %d'\n" % [n, n]
	check(ProgramCache.read_values(many).args.size() == 32, "16 source values")
	check(ProgramCache.read_values(many + note + "Overflow 1'").has("error"), "source value limit")


func _test_images() -> void:
	var folder := OS.get_environment("FTLC_FIXTURES")
	if folder.is_empty() or not folder.is_absolute_path():
		check(false, "missing disposable image directory")
		return
	var cache := ProgramCache.new()
	var stage := folder.path_join("test-output")
	_bytes(stage, 0)
	var first := cache.accept(stage, 1)
	_bytes(stage, 1)
	var second := cache.accept(stage, 2)
	_bytes(stage, 0)
	var third := cache.accept(stage, 3)
	check(not first.reused and not second.reused and third.reused and third.path == first.path, "exact image hit after a different build")
	_bytes(first.path, 1)
	_bytes(stage, 0)
	var fourth := cache.accept(stage, 4)
	check(not fourth.reused and fourth.path != first.path, "modified disk image is excluded")
	for n in range(5, 5 + ProgramCache.MAX_IMAGES):
		_bytes(stage, n)
		cache.accept(stage, n)
	check(not FileAccess.file_exists(fourth.path) and cache._recent.size() == ProgramCache.MAX_IMAGES, "bounded cache evicts old images")
	_bytes(stage, 0, ProgramCache.MAX_BYTES + 1)
	var large := cache.accept(stage, 100)
	check(not large.reused and large.path == stage and FileAccess.file_exists(stage), "oversized program stays uncached")
	DirAccess.remove_absolute(stage)
	cache.clear()
	check(cache._recent.is_empty() and not FileAccess.file_exists(stage + "-5"), "cache released")


func _bytes(path: String, value: int, length := 32) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	var data := PackedByteArray()
	data.resize(length)
	data[length - 1] = value
	file.store_buffer(data)
	file.close()


func check(ok: bool, description: String) -> void:
	total += 1
	if not ok:
		failures += 1
		print("FAIL: ", description)
