extends SceneTree

const Wire := preload("res://addons/ftlc_live/internal/packed_frame.gd")
const Geometry := preload("res://addons/ftlc_live/internal/geometry.gd")
var total := 0
var failures := 0


func _initialize() -> void:
	var mixed := Wire.decode(_bytes("mixed.bin"))
	var text := Wire.decode(_bytes("mixed.txt"))
	_test_mixed(mixed, text)
	var empty := Wire.decode(_bytes("empty.bin"))
	_check(empty.count == 0 and empty.batches.is_empty() and empty.geometry, "empty packed frame")
	var small := Wire.decode(_bytes("small.bin"))
	_check(small.count == 32 and small.batches.size() == 16 and not small.batches[0].tinted, "16 colors use shared materials")
	var tinted := Wire.decode(_bytes("tinted.bin"))
	_check(tinted.count == 34 and tinted.batches.size() == 1 and tinted.batches[0].tinted, "17 colors use one RGBA batch")
	var colors := {}
	var values: PackedFloat32Array = tinted.batches[0].values
	for i in range(0, values.size(), 16):
		var id := int(values[i+3])
		var rgb := Color(values[i+12], values[i+13], values[i+14], values[i+15]).to_rgba32()
		colors[id] = rgb
	var matched := colors.size() == 34
	for id in 34:
		matched = matched and colors.get(id) == ((0xab0000 + id % 17) << 8 | 255)
	_check(matched, "palette promotion preserves all matrix and color associations")
	var large := Wire.decode(_bytes("large.bin"))
	_check(large.count == 100000 and large.batches.size() == 8 and large.batches[0].values.size() == 150000, "100000 packed boxes")
	var many := Wire.decode(_bytes("many.bin"))
	_check(many.count == 100000 and many.batches.size() == 1 and many.batches[0].values.size() == 1600000, "100000 tinted boxes")
	_test_stream()
	_test_invalid()
	if failures == 0:
		print("PASS packed ", total)
	quit(0 if failures == 0 else 1)


func _test_mixed(frame: Dictionary, text: Dictionary) -> void:
	_check(frame.count == 6 and frame.batches.size() == 6, "one batch per distinct mesh or material")
	_check(frame.text == "snapshot" and frame.controls.Height[0] == 1 and frame.controls.Height == text.controls.Height, "text and slider parity")
	var legacy := Geometry.build(text.shapes)
	var legacy_box: AABB = legacy.get_meta("preview_bounds")
	_check(legacy_box.is_equal_approx(frame.bounds), "world bounds match Godot")
	legacy.free()
	var transforms := {}
	for batch in frame.batches:
		var d: PackedFloat32Array = batch.values
		var basis := Basis(Vector3(d[0], d[4], d[8]), Vector3(d[1], d[5], d[9]), Vector3(d[2], d[6], d[10]))
		transforms[batch.rgb] = Transform3D(basis, Vector3(d[3], d[7], d[11]))
	var box := Transform3D(Basis(Vector3.UP, deg_to_rad(37)).scaled_local(Vector3(2, 3, 4)), Vector3(1, 2, 3))
	_check(box.is_equal_approx(transforms[0xcf2431]) and frame.batches[0].glow == 1.5, "rotated glowing box")
	var sphere := Transform3D(Basis.from_scale(Vector3.ONE * 1.25), Vector3(0, 0, 2))
	_check(sphere.is_equal_approx(transforms[0x223355]), "sphere radius and position")
	var slant: Transform3D = transforms[0x886644]
	_check((slant * Vector3(0, -0.5, 0)).is_equal_approx(Vector3(-2, -4, 3)) and
			(slant * Vector3(0, 0.5, 0)).is_equal_approx(Vector3(4, 0, 1)) and
			is_equal_approx(slant.basis.x.length(), 1.5) and frame.batches[2].pair == Vector2(1, 0.5), "sloped frustum")
	var line: Transform3D = transforms[0x113355]
	_check(line.basis.y == Vector3(0, -4, 0) and line.basis.determinant() > 0, "downward beam")
	_check(frame.batches[4].pair == Vector2(0, 1), "inverted cone")
	var triangle: Transform3D = transforms[0x12ff56]
	_check(triangle.origin == Vector3(-1, 2, 3) and triangle * Vector3.RIGHT == Vector3(3, 2, 2) and
			triangle * Vector3.UP == Vector3(1, 4, 5), "triangle vertices")


func _test_stream() -> void:
	var stream := _bytes("stream.bin")
	var start := 0
	for serial in 3:
		var offset := stream.find(0, start) + 1
		var end := offset + stream.decode_u32(offset + 4)
		var raw := stream.slice(start, end)
		var frame := Wire.decode(raw, serial)
		_check(frame.live and frame.controls.Height[0] == (1.5 if serial == 1 else 1.0), "parameter response %d" % serial)
		_check(Wire.decode(raw, serial + 1).has("error"), "reject stale response %d" % serial)
		start = end
	_check(start == stream.size(), "exact stream consumption")


func _test_invalid() -> void:
	var raw := _bytes("mixed.bin")
	var head := raw.find(0) + 1
	var group := head + Wire.HEADER
	var item := group + Wire.GROUP
	for end in [head - 1, head, head + 3, group - 1, group, item, raw.size() - 1]:
		_reject(raw.slice(0, end), "truncation at %d" % end)
	_reject(raw + PackedByteArray([1]), "extra byte")
	_reject(raw + raw, "two frames")
	_reject(("@ftlc 2\n@box 0 0 0 1 1 1 0 0 0\n").to_utf8_buffer() + raw.slice(head - 1), "text geometry in binary header")
	_reject(("@ftlc 2\n@slider k 1 0 1 1\n@slider k 1 0 1 1\n").to_utf8_buffer() + raw.slice(head - 1), "duplicate key")
	for pair in [[head,0], [head+4,0xffffffff], [head+8,100001], [head+12,4097], [head+12,0],
			[head+16,2], [head+20,1], [group,4], [group+4,13], [group+8,0], [group+8,7],
			[group+12,0x1000000], [raw.size()-4,0]]:
		var invalid := raw.duplicate()
		invalid.encode_u32(pair[0], pair[1])
		_reject(invalid, "invalid integer at %d" % pair[0])
	for pair in [[head+24,NAN], [head+36,-1.0], [head+48,INF], [head+60,-1.0], [group+16,NAN],
			[group+16,17.0], [group+20,0.4], [group+24,INF], [item,NAN], [item+12,-INF],
			[item+12,100001.0], [item+20,0.0], [item+20,-1.0], [item+24,1.0e20]]:
		var invalid := raw.duplicate()
		invalid.encode_float(pair[0], pair[1])
		_reject(invalid, "invalid scalar at %d" % pair[0])
	for pair in [[16,NAN], [12,-0.1], [8,1.5], [4,0.5], [32,-INF]]:
		var invalid := _bytes("many.bin")
		invalid.encode_float(invalid.size() - Wire.TRAILER - pair[0], pair[1])
		_reject(invalid, "corrupt final instance at -%d" % pair[0])


func _bytes(file: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(OS.get_environment("FTLC_FIXTURES").path_join(file))


func _reject(bytes: PackedByteArray, label: String) -> void:
	_check(Wire.decode(bytes).has("error"), "reject " + label)


func _check(ok: bool, label: String) -> void:
	total += 1
	if not ok:
		failures += 1
		print("FAIL: ", label)
