extends SceneTree
const Protocol := preload("res://addons/ftlc_live/internal/protocol.gd")
const Geometry := preload("res://addons/ftlc_live/internal/geometry.gd")
const Watcher := preload("res://addons/ftlc_live/internal/watcher.gd")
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
	if failures == 0:
		print("PASS unit ", total)
	quit(0 if failures == 0 else 1)


func check(ok: bool, description: String) -> void:
	total += 1
	if not ok:
		failures += 1
		print("FAIL: ", description)
