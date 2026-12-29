# FTLC Live wire format

The public interface is [ftlc_live.hpp](../addons/ftlc_live/include/ftlc_live.hpp). Use the header unless you are implementing a producer or testing the decoder. These streams carry values only. The editor never deserializes Godot objects, loads paths or invokes methods specified by a frame.

## Text

Plain UTF-8 stdout is a console result. A line starting with `@ftlc` declares a versioned frame. Use one frame per result. Prefix lines outside a frame may contain messages. Inside a frame lines beginning with `@` are commands. The shared slider command is `@slider key value low high step`. See [limits and key syntax](api.md).

Version 1 starts with `@ftlc 1` and ends with `@end N`. Each geometry command takes the arguments of its C++ method in order. Positions and sizes expand to three space-separated decimal numbers. Colors are unsigned decimal RGB integers. Optional function arguments are mandatory on the wire. Lines use `@cylinder` with equal radii. The legacy shape limit is 4,096.

## Packed frame

Version 2 starts with `@ftlc 2` on its own line. Only messages and slider declarations may follow before the first NUL byte. The binary section follows that byte. All words are little-endian 32-bit unsigned integers or IEEE 754 single-precision floats. There is no padding. Byte offsets are relative to the first byte of the binary section.

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | 4 bytes | ASCII `FTL2` |
| 4 | u32 | Entire binary length including the four-byte trailer |
| 8 | u32 | Total instance count, maximum 100,000 |
| 12 | u32 | Number of nonempty batches, maximum 4,096 |
| 16 | u32 | Mode, 0 for a single run, 1 for a reusable process |
| 20 | u32 | Request number, starting at 0 |
| 24 | 3 × f32 | World AABB minimum, X Y Z |
| 36 | 3 × f32 | World AABB size |
| 48 | 3 × f32 | Camera target at the default orientation |
| 60 | 2 × f32 | Orthographic width and height before aspect and margin |
| 68 | batches | Exactly the number declared above |
| Last 4 | 4 bytes | ASCII `END2` |

The default camera uses 30° yaw and 24° elevation. Projected bounds include the actual ends of cylinders, the corners of boxes, the three triangle vertices and sphere radii. An empty frame uses zero batches and zero bounds.

### Batch

Each batch starts with a 28-byte header followed immediately by its instance data.

| Offset | Type | Meaning |
| --- | --- | --- |
| 0 | u32 | 0 box, 1 sphere, 2 cylinder, 3 triangle |
| 4 | u32 | Floats per instance, 12 or 16 |
| 8 | u32 | Instance count |
| 12 | u32 | Material color in `0xRRGGBB`, white for stride 16 |
| 16 | f32 | Glow from 0 through 16 |
| 20 | 2 × f32 | Bottom and top radius ratios in [0, 1], the larger one equal to 1. Both 1 for other primitives |

Each instance starts with three rows of four floats. Row `i` contains the X, Y, Z basis components along axis `i` followed by the translation along that axis. Stride 16 adds normalized sRGB red, green, blue and opaque alpha. This matches [Godot's MultiMesh buffer](https://docs.godotengine.org/en/4.8/classes/class_renderingserver.html#class-renderingserver-method-multimesh-set-buffer). The decoder checks length, counts, material values, finite transforms, range, positive determinant and color channels before assignment.

## Native source inputs

The editor enables `FTLC_LIVE_VALUES` when compiling the packed SDK. For `FTLC_LIVE(frame, Height, 4.6)` the preprocessor emits a reserved note containing `FTLC-Live/value/1 Height 4.6`. The plugin removes those notes from the displayed diagnostics. After a successful compile it validates the names and literals and appends `@Height` and `4.6` as two separate arguments. No source text is evaluated by the editor. These inputs are independent of the 16 slider slots. They remain fixed until the next source build and are repeated in each `@next` request. The request line including its newline must fit in 4,095 bytes.

## Lifetime and limits

A one-shot preview must exit with status 0. A reusable producer sends the initial frame with sequence 0, flushes stdout, then waits for `@next N` followed by optional alternating key and decimal value tokens and a newline on stdin. Each request carries the entire override set. Numbers increase by one. The next response must echo the number in a complete mode 1 frame. Unsolicited frames are unsupported. EOF on stdin ends the loop.

A response has a 2 MiB budget for the combined text prefix and stderr. The separator and binary data have a separate bound of one byte plus `68 + 4096 × 28 + 100000 × 64 + 4` bytes. The reader checks the actual size against the declared batch layout. Errors, cancellation and stale results never replace the last validated preview.
