# C++ preview API

A preview is a short-lived C++ program. Use [hello.cpp](../addons/ftlc_live/examples/hello.cpp) as a starting point. The editor supplies the directory containing [ftlc_live.hpp](../addons/ftlc_live/include/ftlc_live.hpp) on the include path. No linking or initialization of Godot in the child process is required.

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

Moving a slider runs the latest executable with alternating key and value arguments. Edits during a run are coalesced. The controls reset button discards the overrides. A source edit always triggers a fresh build.

## Input, output and limits

- The compiler receives the selected source with `--cache=off -O0`, the SDK include path, `-MMD -MT live -MF` and a unique output path. Use local header files for additional implementation. The default build accepts one translation unit. Programs must finish without interactive stdin.
- The watcher checks file contents roughly every 85 ms and waits 75 ms for clustered writes. It also checks for newer edits before publishing a result. A frame can take longer when the editor is busy or unfocused.
- Output is UTF-8. Plain text goes to the console. The helper writes a versioned block starting with `@ftlc 1` and ending with `@end N`. Inside the block, lines beginning with `@` are reserved commands. Use ordinary text for messages. The parser accepts a bounded list of numbers and names. No arbitrary Godot calls or resource paths are interpreted from stdout.
- A build has 15 s, a program has 5 s. Combined stdout and stderr are capped at 2 MiB per process. The output panel shows up to 32,768 characters per stream, with shorter failure diagnostics. A preview can contain 4,096 shapes and 16 controls. Coordinates and scalar magnitudes are limited to 100,000.
- The dependency list is limited to 512 files and 16 MiB. A failed first compile might not provide dependency data. The fallback follows simple relative quoted includes. Use **Rebuild** after fixing a missing dependency not reported by the compiler, such as a macro-generated include.
- The binaries and dependency files go under the Godot cache directory and are removed on normal shutdown. **Stop** terminates the current direct child. Programs that spawn other processes, perform file operations or access a network retain the usual permissions of the current user. Do not run untrusted programs. This plugin is an editor tool and is not required by an exported game.
