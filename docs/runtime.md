# Reload native game logic

In Godot 4.8 open the [demo project](../project.godot), press **F5**, then click **Start motion.cpp**. Edit `Speed` in [motion.cpp](../addons/ftlc_live/examples/motion.cpp) from `2.0` to `-3.0` and save. The marker reverses direction from its current position. Try a broken expression and fix it while the marker keeps moving. **Stop** cancels the build, watch and native workers. The separate editor tab still previews complete frames and text.

## State and inputs

Use this path for a pure calculation. Godot keeps the committed game state, collects input, renders and handles side effects. The C++ function reads one request, advances the state and returns one self-contained response. Put the previous state in every request. Send time explicitly and include one-shot input only once. A worker can be replaced at any point between two requests. Local statics, heap objects, file descriptors, existing GDExtensions and engine classes do not migrate.

The helper [ftlc_tick.hpp](../addons/ftlc_live/include/ftlc_tick.hpp) owns stdin and stdout. Return the byte count from `std::snprintf`, or a negative value on error. Reserve stderr for diagnostics. A minimal working C++ implementation is [motion.cpp](../addons/ftlc_live/examples/motion.cpp). Keep the input schema stable or migrate it in your decoder. There is no implicit game serialization.

## Tuning without changing machine code

For parameters you edit often, construct `ftlc::Values inputs(argc, argv)` in `main`, read `FTLC_LIVE(inputs, Speed, 2.0)` and capture that value in the callback. Each save still compiles and launches a fresh worker. The build cache checks for an exact match and sends the updated values to the new process as arguments. See [literal formats and limits](api.md#editable-source-values). A standalone compile uses the C++ literal as written. Changes to formulas and ordinary constants use the same probe and handover.

The optional `worker.reuse_count()` reports how many builds selected a byte-identical cached executable during the node's lifetime. `Runtime.summary(detail)` extracts a short diagnostic for an overlay. The full compiler output remains available on the failure signal.

## Godot side

Attach a script like this to a Node in your game, then connect a button's `pressed` signal to `start_motion`. Use a source you trust. The full [demo script](../demo.gd) also handles errors, status and manual Stop.

```gdscript
extends Node

const Runtime := preload("res://addons/ftlc_live/runtime.gd")
var worker := Runtime.new()
var angle := 0.0
var elapsed := 0.0

func _ready() -> void:
    add_child(worker)
    worker.reply.connect(func(next: float): angle = next)
    worker.failed.connect(func(stage, detail): push_warning(stage + " " + detail))

func start_motion() -> void:
    worker.start_source("res://addons/ftlc_live/examples/motion.cpp", "0 0.01", decode)

func decode(line: String) -> Variant:
    if not line.is_valid_float() or not is_finite(line.to_float()):
        return null
    return line.to_float()

func _process(delta: float) -> void:
    worker.poll()
    elapsed = minf(elapsed + delta, 0.1)
    if worker.available() and worker.submit("%.12f %.9f" % [angle, elapsed]):
        elapsed = 0.0
```

### Lifecycle

1. Add the node to the running scene tree. Opening the editor or adding the node by itself executes no C++. `start_source(source, probe, decode, compiler = "")` arms the file and headers. Compilation and process launch run off the main thread. Runtime builds use the same native compiler detection, cache and dependency checks as the editor, with `-DFTLC_LIVE_STEPS=1 -DFTLC_LIVE_VALUES=1` instead of the geometry define.
2. Call `poll()` every frame, including while the game is paused if changes should apply then. A candidate processes the supplied probe. Your decoder must return `null` for any invalid result and have no side effects. Probe values are discarded. The source is checked again after a successful probe. A failed compile, probe or timeout leaves the active process alone.
3. The `activated` signal marks a switch between requests. One previous process is kept until the new one returns its first valid gameplay response. If that first step fails, the previous process receives the same input once. A later failure with no fallback emits `failed(stage, detail)` and stops that worker. Keep the last committed state in your scene. A new valid build or an explicit restart can resume from it.
4. `submit(input)` returns a boolean. Only one step can be outstanding. Keep accumulated time and pending input until submission succeeds. Consume the validated value in `reply(value)`. Watch for `failed` even after activation. `stop()` and leaving the tree stop direct children and clear session files.
5. Keep the worker deterministic. A test input and a replayed request may run more than once. Save files, audio, network requests and other side effects belong **after** a committed reply.

### Limits

Requests and replies are nonempty UTF-8 lines. The payloads must contain no CR, LF or NUL. Requests are limited to 4,084 bytes and responses to 32,768 bytes, excluding the helper's sequence prefix and newline. Stderr is limited to 4,096 bytes between replies. The step timeout defaults to 3,000 ms and can be set with `timeout_ms`. The compiler has its own 15-second deadline. Idle workers may wait indefinitely.

On macOS, a pipe can accept only 512 bytes after a short probe. Version 0.4.1 writes in chunks of at most 512 bytes on the supported Unix path. If a chunk cannot be written, the next `poll()` continues at the same offset within the original step deadline. A successful `submit` means the input is queued. Never submit the same input again while it is pending. If a write stalls until the deadline, the failure includes the byte counts. A child exit reports its exit code and any bounded stderr. Announce a successful gameplay update after `reply`, since the probe can succeed even when the first real step later fails.

## Ship a game without a compiler

Build the step executable separately for the target OS and architecture. For example, from the demo root on the tested Mac:

```sh
ftlc --cache=off -O0 -I addons/ftlc_live/include addons/ftlc_live/examples/motion.cpp -o motion
```

Include the executable as a real executable file alongside the game binary. Preserve execution permissions and sign nested code before signing the application. A path inside a Godot pack cannot be launched directly. Use `worker.start_executable(OS.get_executable_path().get_base_dir().path_join("motion"), "0 0.01", decode)` instead of `start_source`. This path spawns only that file, with no compiler or source watcher. Keep the runtime script and its preloaded dependencies in your export. No MCP connection is needed.

**Trust boundary.** Both modes run native code as the current user. A timeout limits waiting for a reply. It does not sandbox the program, undo its side effects or guarantee termination of processes it starts. Enable source watching only for trusted local development.
