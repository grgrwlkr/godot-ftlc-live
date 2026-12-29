# FTLC Live for Godot

[Русская инструкция](docs/README.ru.md) · [Download the plugin](https://github.com/grgrwlkr/godot-ftlc-live/releases/latest/download/ftlc-live-godot.zip) · [C++ API](docs/api.md)

Save a C++ file and see its output in the **FTLC Live** tab in Godot 4.8. Inspect geometry with an orbit camera, change parameters without recompiling, or use ordinary stdout for a text-only program. A failed build leaves the last working model on screen.

**Version 0.4.1** fixes interrupted [native steps](docs/runtime.md) and slider updates on Macs with small pipe buffers. Replace the complete `addons/ftlc_live` folder and re-export any shipped game. The C++ API and message sizes are unchanged.

Press **F5** in the demo and click **Start motion.cpp**. In [motion.cpp](addons/ftlc_live/examples/motion.cpp) change `Speed, 2.0` to `Speed, -3.0` and save. The marker reverses from its current position. Break the expression and the previous build keeps moving. The game owns the state and sends it with each step.

The editor tab reuses identical native builds. Use `FTLC_LIVE(frame, Height, 4.6)` for a number you edit frequently in C++. The compiler checks the source on every save. The editor passes the new value to a fresh process and can reuse the executable when every byte matches. A change to the calculation still produces a new program.

| Original C++ | After changing two constants and saving |
|:---:|:---:|
| ![A 4.6 m red lighthouse in the Godot editor](docs/images/beacon.png) | ![The same editor showing the new 6.2 m blue lighthouse](docs/images/changed.png) |

## Try it

1. Install [Godot 4.8](https://godotengine.org/download/) and [FTLC](https://rysana.com/ftlc). This release was tested with FTLC 0.5.5 on Apple silicon macOS. Other platforms are unverified.
2. Clone this repository or [download the demo project](https://github.com/grgrwlkr/godot-ftlc-live/releases/latest/download/ftlc-live-demo.zip). Import `project.godot`. Select **FTLC Live** in the editor's main tab bar. No need to run the game.
3. Check that `beacon.cpp` is selected. Press **Start**. If needed, use the tools button to select the FTLC executable. The plugin checks `FTLC`, `~/.local/bin/ftlc`, Homebrew, `/usr/local/bin` and the editor's `PATH`.
4. Open [beacon.cpp](addons/ftlc_live/examples/beacon.cpp) in your code editor. In `draw_beacon`, change `TowerHeight` from `4.6` to `6.2` and `Stripe` from `0xe64b38` to `0x287bd8`. Save. The same running Godot editor should show a taller blue lighthouse. Hover over the elapsed time to check whether the executable was reused. Change **Tide** or **Pines** to update the running process without compiling.
5. Try an invalid expression. Inspect the [compiler diagnostic](docs/images/error.png), fix it and save. **Stop** cancels the running child and stops monitoring the file.

For a larger scene, use the folder button to open [city.cpp](addons/ftlc_live/examples/city.cpp) and press **Start**. Try **Objects** at 1,000, 10,000 and 100,000. Move **Colors** from 8 to 1,024. With a single box mesh and fixed glow, the editor draws the whole city with one `MultiMesh`. Each building is an instance in that buffer. Use **F** to refit after orbiting. [See the city and its controls](docs/images/city.png).

**Run only trusted code.** Start authorizes native execution of the selected program, including subsequent edits and header changes. The program runs with your account's access to files and the network. A separate process and timeouts are not a security sandbox. Opening the project alone does not compile or launch C++.

## Add it to an existing project

Extract the plugin ZIP at the project root so that `res://addons/ftlc_live/plugin.cfg` exists. Enable **FTLC Live** under **Project → Project Settings → Plugins**. Choose a C++ source using the folder button. Start again after switching sources. The file-manager button reveals the selected file.

A program with `int main()` can simply print text. For 3D, include the bundled header. The plugin supplies the include path.

```cpp
#include <ftlc_live.hpp>

int main(int argc, char **argv) {
    ftlc::Frame frame(argc, argv);
    const auto height = FTLC_LIVE(frame, Height, 2.0);
    frame.box({0, height / 2, 0}, {2, height, 2}, 0x387fc9);
    frame.sphere({0, height + 0.5, 0}, 0.5, 0xff9838);
    return frame.finish();
}
```

The [source values guide](docs/api.md#editable-source-values) covers number formats, the per-session cache and the difference between a source edit and a slider. Existing programs can continue to use ordinary C++ values. The packed preview still supports up to 100,000 instances.

## Work in the editor

- Drag to orbit, right-drag or middle-drag to pan, and scroll or pinch to zoom. Press **F** or click the frame button to recenter. With the preview focused, the arrow keys and **+** / **−** also work.
- **In scene** mirrors the preview into the current `Node3D` scene in local coordinates. It is a temporary, ownerless layer. Stopping, changing scenes or disabling the plugin removes it. The model is excluded from saved scenes.
- The circular arrow in the toolbar forces a build. The one next to **Parameters** restores the defaults in your program. The time shown covers compilation when needed, execution, validation and applying the model. Hover for a breakdown. File detection, debounce and screen presentation are outside that number.

## Scope

FTLC builds a single translation unit and its headers as a standalone program. The plugin watches dependencies reported by `-MMD`. For geometry previews, the following rules apply. On failed builds it also follows relative quoted includes. Ordinary programs run in a fresh process and must exit successfully. The [optional `ftlc::serve` callback](docs/api.md#reusing-a-process) keeps the process alive for slider changes. Each response must pass validation. A source edit stops the old process and starts a new build.

The [macOS target in FTLC 0.5.5](https://github.com/rysana-os/ftlc/blob/0.5.5/docs/targets/a64-macos.md) cannot emit the dynamic libraries used by [GDExtension](https://docs.godotengine.org/en/4.8/tutorials/scripting/cpp/gdextension_cpp_example.html). The [runtime adapter](addons/ftlc_live/runtime.gd) reloads an explicitly selected stateless calculation. Godot keeps the state. Existing engine classes, GDExtension binaries and private C++ memory cannot be hot-swapped. Exported games can use a prebuilt native worker without installing FTLC.

See [the API and limits](docs/api.md), [verification instructions](docs/testing.md) and [design decisions](DECISIONS.md).

## License

[MIT](LICENSE) covers the plugin, header, tests and examples. Godot and FTLC are independent prerequisites distributed by their respective projects. This community plugin is unaffiliated with them.
