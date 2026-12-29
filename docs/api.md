# C++ preview API

This page covers the editor tab. For a running scene use [native game steps](runtime.md).

A preview is a standalone C++ program. Use [hello.cpp](../addons/ftlc_live/examples/hello.cpp) as a starting point. The editor supplies the directory containing [ftlc_live.hpp](../addons/ftlc_live/include/ftlc_live.hpp) on the include path. No linking or initialization of Godot in the child process is required.

## Geometry

Create one `ftlc::Frame frame(argc, argv)` in `main`. Add shapes, then `return frame.finish();`. The editor accepts a complete frame only when the program exits successfully. Each result replaces the entire preview. Use `ftlc::Vec3{x, y, z}` or a braced initializer. Godot uses a right-handed coordinate system with Y up. All lengths use scene units.

| Call on `frame` | Meaning |
| --- | --- |
| `box(center, size, rgb, yaw = 0, glow = 0)` | Full positive dimensions. Yaw rotates around Y in degrees. |
| `sphere(center, radius, rgb, glow = 0)` | Positive radius. |
| `cylinder(a, b, radius_a, radius_b, rgb, glow = 0)` | Ends at two different points. One radius may be zero to make a cone. |
| `line(a, b, radius, rgb, glow = 0)` | A solid beam with a circular cross section. |
| `triangle(a, b, c, rgb, glow = 0)` | Three non-collinear points. Both faces are visible. |
| `slider(key, initial, low, high, step = 0.1)` | Declares an editor control and returns the current double value. |

Colors are sRGB integers such as `0xff8844`. Glow sets material emission in the range 0–16. Keep dimensions and radii above `0.00001`, except for the tip of a cone.

## Editable source values

For a number or color that you tune in a C++ editor, wrap the literal in `FTLC_LIVE`. Each save still invokes the native compiler and checks dependencies. FTLC emits the source value in a reserved compiler note. The plugin supplies it to the program as data. When only the value changed and its type stayed the same, the generated executable can be identical to one already run in this session.

```cpp
#include <ftlc_live.hpp>

int main(int argc, char **argv) {
    ftlc::Frame frame(argc, argv);
    const auto height = FTLC_LIVE(frame, TowerHeight, 4.6);
    const auto stripe = FTLC_LIVE(frame, Stripe, 0xe64b38);
    frame.box({0, height / 2, 0}, {2, height, 2}, stripe);
    return frame.finish();
}
```

- Use a frame constructed with `argc, argv` or the frame passed to a `serve` callback. The editor reserves key/value pairs beginning with `@` for these inputs.
- Use up to 16 unique, unquoted names. Each name starts with an ASCII letter and contains up to 32 ASCII letters, digits or underscores. The name in the example is `TowerHeight`.
- Supply one unsuffixed decimal `int` or `double` literal or a hexadecimal RGB integer such as `0xff8844`. Keep the literal within 40 characters. Use `6.0` to keep a `double` when changing `4.6`. Put formulas, variables and function calls outside the macro. The value in the editor is a runtime value and cannot initialize a `constexpr`.
- A change to the type or computation may generate a different executable. On macOS its first launch can take substantially longer than launching an existing file. The timer tooltip reports reuse and time to first output, including any work done before the first write.
- Without the editor's compile flags, or with `FTLC_LIVE_TEXT`, the macro expands to its literal. Plain C++ programs do not need the macro.

The session keeps at most eight compiler outputs of up to 2 MiB each. Before reuse it compares the entire fresh output with the saved bytes and verifies the file on disk again. This also helps with comments and undo. Larger executables still run through the normal path. Every accepted build starts a new process, including on a cache hit. No compiled program is shared across sessions.

## Parameters

Pass `argc` and `argv` to the frame so the program receives overrides. Slider keys must be unique, start with an ASCII letter and contain at most 32 letters, digits or underscores. The minimum must be less than the maximum and the step must be positive.

```cpp
#include <ftlc_live.hpp>

int main(int argc, char **argv) {
    ftlc::Frame frame(argc, argv);
    const auto radius = frame.slider("Radius", 1.0, 0.2, 3.0, 0.1);
    frame.cylinder({0, 0, 0}, {0, 3, 0}, radius, 0, 0x279583);
    frame.line({0, 0, 0}, {2, 2, 1}, 0.05, 0xfe803b);
    frame.triangle({0, 3, 0}, {0, 4, 0}, {1, 3.5, 0}, 0xfceebb);
    return frame.finish();
}
```

For a one-shot frame, moving a slider runs the latest executable with alternating key and value arguments. Edits during a run are coalesced. The controls reset button discards the overrides. A source edit always triggers a fresh build.

## Reusing a process

Use `ftlc::serve` to skip process startup when moving sliders. It calls your function once at launch and once for each requested update. The callback gets a fresh frame and must describe the entire result. Return from the callback normally. The helper finishes the frame for you.

```cpp
#include <ftlc_live.hpp>

void draw(ftlc::Frame &frame) {
    const auto h = frame.slider("Height", 2.0, 0.5, 5.0);
    frame.box({0, h / 2, 0}, {2, h, 2}, 0x387fc9);
}

int main(int argc, char **argv) {
    return ftlc::serve(argc, argv, draw);
}
```

Static and global values persist across requests. Keep per-frame state inside the callback, or manage caches deliberately. Each response has its own sequence number and timeout. The editor commits a complete validated response while the process is alive. Saving a tracked file, rebuilding, changing source, stopping or disabling the plugin terminates that process. A failed response leaves the previous model visible.

The helper owns stdin. Write ordinary messages to stdout during the callback, before the buffer, and diagnostics to stderr. Do not write asynchronously between frames. A standalone compile without the editor's macro runs the callback once and emits text.

## Large scenes

In the editor, [the C++ producer](../addons/ftlc_live/include/ftlc_live_binary.hpp) groups transforms by primitive, cylinder radius ratio and glow. Each group uses one material per color for up to 16 colors. On the 17th distinct color it converts the group to a single buffer with an RGBA value per instance. Distinct meshes and emission strengths still require different groups. For a large palette, keep other material properties consistent.

One instance is one call to `box`, `sphere`, `cylinder`, `line` or `triangle`. The [city example](../addons/ftlc_live/examples/city.cpp) can draw 100,000 boxes in one `MultiMesh`. More complex shapes can still be expensive to render. Camera framing is computed for the default orbit. Your manual view persists across updates until you press **F**.

## Input, output and limits

- The compiler receives the selected source with `--cache=off --color=never -O0 -DFTLC_LIVE_BINARY=1 -DFTLC_LIVE_VALUES=1`, the SDK include path, `-MMD -MT live -MF` and a stable output name inside a private session directory. The build accepts one translation unit and its headers.
- After a successful build the watcher polls at 40 ms for up to eight files totaling at most 256 KiB. Larger sets, failed builds and initial scans use 85 ms. Compilation overlaps the 32 ms quiet period after a detected edit. The editor rechecks the inputs before launching the compiled program and again before publishing a frame. A busy or unfocused editor may take longer.
- Plain UTF-8 stdout still works. The bundled header uses the [version 2 format](protocol.md) in the editor. Each frame can have 100,000 shapes, 4,096 batches and 16 controls. Coordinates and scalar magnitudes are limited to 100,000. The maximum binary size is 6,514,760 bytes, including all headers and the trailer.
- Older `@ftlc 1` streams remain supported with their original limit of 4,096 shapes. To request this format explicitly, put `#define FTLC_LIVE_TEXT` before including the header. Text frames end with `@end N`. In either version lines beginning with `@` inside a frame are reserved. Keep text free of NUL bytes.
- A build has 15 s and a run or parameter request has 5 s. Idle time between callbacks is unlimited. Combined text output and stderr are capped at 2 MiB per build or response, separate from the binary budget. The panel shows up to 32,768 characters per stream, with shorter failure diagnostics.
- The dependency list is limited to 512 files and 16 MiB. A failed first compile might not provide dependency data. The fallback follows simple relative quoted includes. Use **Rebuild** after fixing a missing dependency not reported by the compiler, such as a macro-generated include.
- The binaries and dependency files go under the Godot cache directory and are removed on normal shutdown. **Stop** terminates the current direct child. Programs that spawn other processes, perform file operations or access a network retain the usual permissions of the current user. Do not run untrusted programs. Projects that use only the preview tab need no FTLC Live code in their exported game.
