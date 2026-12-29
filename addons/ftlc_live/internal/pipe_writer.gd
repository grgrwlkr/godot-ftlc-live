@tool
extends RefCounted
## Godot reports success or failure, not how many bytes write(2) accepted.
## Stay within the POSIX atomic bound so a failed write sends no bytes.

const ATOMIC_BYTES := 512


static func advance(stream: Object, data: PackedByteArray, offset: int) -> int:
	# Other backends may have accepted part of a failed write. Never replay it.
	if OS.get_name() not in ["macOS", "Linux", "FreeBSD", "NetBSD", "OpenBSD"]:
		return data.size() if stream.store_buffer(data) else -1
	if data.size() <= ATOMIC_BYTES:
		return data.size() if stream.store_buffer(data) else 0
	while offset < data.size():
		var end := mini(offset + ATOMIC_BYTES, data.size())
		if not stream.store_buffer(data.slice(offset, end)):
			break
		offset = end
	return offset
