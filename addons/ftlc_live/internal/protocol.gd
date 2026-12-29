@tool
extends RefCounted
## Parse a complete stdout snapshot before touching any visible node.

const MAX_SHAPES := 4096
const MAX_PARAMETERS := 16
const MAX_VALUE := 100000.0
const FIELD_COUNT := {"box": 9, "sphere": 6, "cylinder": 10, "triangle": 11}
const COLOR_INDEX := {"box": 6, "sphere": 4, "cylinder": 8, "triangle": 9}


static func parse(text: String, packed := false) -> Dictionary:
	var shapes: Array = []
	var controls: Dictionary = {}
	var messages := PackedStringArray()
	var state := 0
	var line_number := 0
	var key_format := RegEx.create_from_string("^[A-Za-z][A-Za-z0-9_]{0,31}$")
	for raw_line in text.split("\n"):
		line_number += 1
		var line := raw_line.strip_edges()
		if not line.begins_with("@") or (state == 0 and not line.begins_with("@ftlc")):
			messages.append(raw_line)
			continue
		var parts := line.trim_prefix("@").split(" ", false)
		if parts.is_empty():
			return _error(line_number, "Missing command")
		var kind := parts[0]
		if kind == "ftlc" and state == 0 and line == ("@ftlc 2" if packed else "@ftlc 1"):
			state = 1
			continue
		if state != 1:
			return _error(line_number, "Expected a single supported FTLC frame")
		if packed and kind != "slider":
			return _error(line_number, "Only sliders and messages may precede a packed frame")
		if kind == "end":
			if parts.size() != 2 or parts[1] != str(shapes.size()):
				return _error(line_number, "Shape count mismatch")
			state = 2
			continue
		if kind == "slider":
			if parts.size() != 6 or controls.size() >= MAX_PARAMETERS:
				return _error(line_number, "Invalid slider or control limit reached")
			var key := parts[1]
			if controls.has(key) or not key_format.search(key):
				return _error(line_number, "Invalid or duplicate slider key")
			var param := _numbers(parts, 2)
			if param.is_empty() or param[1] >= param[2] or param[0] < param[1] or param[0] > param[2] or param[3] <= 0:
				return _error(line_number, "Invalid slider value, range or step")
			controls[key] = param
			continue
		if not FIELD_COUNT.has(kind) or parts.size() != FIELD_COUNT[kind] + 1:
			return _error(line_number, "Unknown command or wrong argument count")
		if shapes.size() >= MAX_SHAPES:
			return _error(line_number, "More than %d shapes" % MAX_SHAPES)
		var color_index: int = COLOR_INDEX[kind]
		var values := _numbers(parts, 1, color_index)
		if values.is_empty() or not _valid_dimensions(kind, values):
			return _error(line_number, "Invalid coordinates, dimensions, color or glow")
		shapes.append([kind, values])
	if packed and state != 1:
		return {"error": "Missing @ftlc 2 header."}
	if not packed and state == 1:
		return {"error": "Incomplete frame. Return frame.finish() from main()."}
	return {"shapes": shapes, "count": shapes.size(), "controls": controls,
		"text": "\n".join(messages).strip_edges(), "geometry": packed or state == 2}


static func _numbers(parts: PackedStringArray, offset: int, color_index := -1) -> PackedFloat64Array:
	var result := PackedFloat64Array()
	for i in range(offset, parts.size()):
		var token := parts[i]
		if token.length() > 40 or not token.is_valid_float():
			return PackedFloat64Array()
		var value := token.to_float()
		if not is_finite(value):
			return PackedFloat64Array()
		if i - offset == color_index:
			if not token.is_valid_int() or value < 0 or value > 0xffffff:
				return PackedFloat64Array()
		elif absf(value) > MAX_VALUE:
			return PackedFloat64Array()
		result.append(value)
	return result


static func _valid_dimensions(kind: String, v: PackedFloat64Array) -> bool:
	if v[-1] < 0.0 or v[-1] > 16.0:
		return false
	match kind:
		"box":
			return minf(v[3], minf(v[4], v[5])) > 0.00001
		"sphere":
			return v[3] > 0.00001
		"cylinder":
			return minf(v[6], v[7]) >= 0 and maxf(v[6], v[7]) > 0.00001 and point(v, 0).distance_squared_to(point(v, 3)) > 1e-10
		"triangle":
			var a := point(v, 0)
			return (point(v, 3) - a).cross(point(v, 6) - a).length_squared() > 1e-14
	return false


static func point(v: PackedFloat64Array, offset: int) -> Vector3:
	return Vector3(v[offset], v[offset + 1], v[offset + 2])


static func _error(line: int, message: String) -> Dictionary:
	return {"error": "stdout %d · %s" % [line, message]}
