@tool
extends RefCounted
## Decode a complete, bounded byte stream off the main thread. Never load a
## resource path, deserialize a Variant or touch a scene from the wire.

const Protocol := preload("protocol.gd")
const MAX_TEXT := 2 * 1024 * 1024
const MAX_SHAPES := 100000
const MAX_GROUPS := 4096
const HEADER := 68
const GROUP := 28
const TRAILER := 4
const MAX_BINARY := HEADER + MAX_GROUPS * GROUP + MAX_SHAPES * 64 + TRAILER
const KINDS := ["box", "sphere", "cylinder", "triangle"]
const SLICE := 4096


# Shared by the pipe reader (for framing) and the standalone decoder. Offset
# points to FTL2, immediately after the text prefix and its NUL separator.
static func envelope(raw: PackedByteArray, offset: int, sequence: int) -> Dictionary:
	if offset < 1 or offset > MAX_TEXT + 1 or raw.size() - offset < HEADER:
		return {"error": "Incomplete packed header."}
	if raw.decode_u32(offset) != 0x324c5446:
		return {"error": "Unsupported packed frame version."}
	var length := raw.decode_u32(offset + 4)
	var count := raw.decode_u32(offset + 8)
	var groups := raw.decode_u32(offset + 12)
	var flags := raw.decode_u32(offset + 16)
	var serial := raw.decode_u32(offset + 20)
	if count > MAX_SHAPES or groups > mini(count, MAX_GROUPS) or (count > 0 and groups == 0):
		return {"error": "Invalid packed shape or batch count."}
	var overhead := HEADER + groups * GROUP + TRAILER
	if length < overhead + count * 48 or length > overhead + count * 64 or length % 4:
		return {"error": "Invalid packed byte count."}
	if flags > 1 or (sequence > 0 and flags != 1) or serial != sequence:
		return {"error": "Unexpected packed frame sequence or mode."}
	return {"end": offset + length, "count": count, "groups": groups, "live": flags == 1}


static func decode(raw: PackedByteArray, sequence := 0) -> Dictionary:
	var split := raw.find(0)
	if split < 0:
		if sequence != 0:
			return {"error": "Missing packed response."}
		if raw.size() > MAX_TEXT:
			return {"error": "Output exceeds 2 MiB."}
		return Protocol.parse(raw.get_string_from_utf8())
	var offset := split + 1
	var info := envelope(raw, offset, sequence)
	if info.has("error"):
		return info
	if raw.size() != info.end or raw.decode_u32(raw.size() - TRAILER) != 0x32444e45:
		return {"error": "Incomplete packed frame or unexpected trailing bytes."}
	var frame := Protocol.parse(raw.slice(0, split).get_string_from_utf8(), true)
	if frame.has("error"):
		return frame
	var bounds := raw.slice(offset + 24, offset + HEADER).to_float32_array()
	for n in bounds:
		if not is_finite(n) or absf(n) > 2000000.0:
			return {"error": "Invalid packed camera bounds."}
	var size := Vector3(bounds[3], bounds[4], bounds[5])
	var span := Vector2(bounds[9], bounds[10])
	if size.x < 0 or size.y < 0 or size.z < 0 or span.x < 0 or span.y < 0:
		return {"error": "Negative packed size or camera span."}
	if info.count > 0 and (size == Vector3.ZERO or span == Vector2.ZERO):
		return {"error": "Missing packed extents."}
	frame["bounds"] = AABB(Vector3(bounds[0], bounds[1], bounds[2]), size)
	frame["center"] = Vector3(bounds[6], bounds[7], bounds[8])
	frame["span"] = span
	frame["count"] = info.count
	frame["live"] = info.live
	var batches := []
	var offset_end := raw.size() - TRAILER
	var pos := offset + HEADER
	var remaining: int = info.count
	var slices := []
	for _i in info.groups:
		if offset_end - pos < GROUP:
			return {"error": "Truncated batch header."}
		var kind := raw.decode_u32(pos)
		var stride := raw.decode_u32(pos + 4)
		var instances := raw.decode_u32(pos + 8)
		var rgb := raw.decode_u32(pos + 12)
		var glow := raw.decode_float(pos + 16)
		var pair := Vector2(raw.decode_float(pos + 20), raw.decode_float(pos + 24))
		pos += GROUP
		if kind >= KINDS.size() or (stride != 12 and stride != 16) or instances < 1 or instances > remaining:
			return {"error": "Invalid batch kind, stride or instance count."}
		if rgb > 0xffffff or (stride == 16 and rgb != 0xffffff) or not (glow >= 0 and glow <= 16):
			return {"error": "Invalid batch color or glow."}
		if not pair.is_finite() or pair.x < 0 or pair.y < 0 or maxf(pair.x, pair.y) != 1 or (kind != 2 and pair != Vector2.ONE):
			return {"error": "Invalid mesh radii."}
		var end := pos + instances * stride * 4
		if end > offset_end:
			return {"error": "Truncated batch buffer."}
		var values := raw.slice(pos, end).to_float32_array()
		for start in range(0, instances, SLICE):
			slices.append([values, stride, start * stride, mini(start + SLICE, instances) * stride])
		batches.append({"kind": KINDS[kind], "pair": pair, "rgb": rgb, "glow": glow,
			"tinted": stride == 16, "count": instances, "values": values})
		remaining -= instances
		pos = end
	if remaining != 0 or pos != offset_end:
		return {"error": "Packed counts do not match the buffers."}
	if not _validate(slices, info.count):
		return {"error": "Invalid transform or instance color."}
	frame["batches"] = batches
	return frame


# Jobs only read the immutable buffers. The receiving thread joins every task
# before transferring ownership to the editor. Never block the UI on the scan.
static func _validate(slices: Array, count: int) -> bool:
	var valid: Array[bool] = []
	valid.resize(slices.size())
	if count > SLICE:
		var task := WorkerThreadPool.add_group_task(_check_slice.bind(slices, valid), slices.size(),
				mini(6, slices.size()), false, "FTLC Live matrix validation")
		WorkerThreadPool.wait_for_group_task_completion(task)
	else:
		for i in slices.size():
			_check_slice(i, slices, valid)
	return not valid.has(false)


static func _check_slice(index: int, slices: Array, valid: Array[bool]) -> void:
	var job: Array = slices[index]
	var data: PackedFloat32Array = job[0]
	var stride: int = job[1]
	for i in range(job[2], job[3], stride):
		# A basis column can be the difference of two legal endpoints. Positive
		# determinant rejects singular and flipped matrices, NaN and zero scale.
		var x := Vector3(data[i], data[i+4], data[i+8])
		var y := Vector3(data[i+1], data[i+5], data[i+9])
		var z := Vector3(data[i+2], data[i+6], data[i+10])
		if not (x.length_squared() <= 1.21e11 and y.length_squared() <= 1.21e11 and z.length_squared() <= 1.21e11
				and x.cross(y).dot(z) > 0.0 and absf(data[i+3]) <= Protocol.MAX_VALUE
				and absf(data[i+7]) <= Protocol.MAX_VALUE and absf(data[i+11]) <= Protocol.MAX_VALUE):
			return
		if stride == 16 and not (data[i+12] >= 0 and data[i+12] <= 1 and data[i+13] >= 0 and data[i+13] <= 1
				and data[i+14] >= 0 and data[i+14] <= 1 and data[i+15] == 1):
			return
	valid[index] = true
