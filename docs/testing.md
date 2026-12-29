# Verification

Run on a macOS build machine with Godot 4.8, FTLC and Bash available. The scripts use a disposable project with spaces in its path, a separate home and a temporary cache. They never edit the demo in the working checkout. Set `TMPDIR` to a writable local volume with executable support.

```sh
export GODOT="$(command -v godot)"
export FTLC="$(command -v ftlc)"
bash tests/run.sh
```

The default command compiles both SDK formats with FTLC. It checks geometry, corrupt packets, stale sequences, palette changes and the final record of a 100,000-instance buffer. An isolated headless editor then opens the actual dock, selects the example, presses Start, edits files and checks geometry, stdout and parameters. It exercises failed builds, recovery, nested includes, rapid saves, scene changes, serialization, timeout of a single run and a reused callback, limits, cancellation and plugin shutdown.

To check the C++ producer separately with Apple Clang, AddressSanitizer and UndefinedBehaviorSanitizer, set `FTLC_FIXTURES` to a new private directory on a writable volume. The fixture script creates executables and captured frames there.

```sh
FTLC_FIXTURES="$(mktemp -d)" bash tests/fixtures.sh --sanitize
```

## Inspect rendered frames

A graphical macOS session is required. Capture is limited to the plugin area in a test editor. It does not capture the desktop.

```sh
export FTLC_CAPTURE_DIR="$PWD/build/preview"
export FTLC_WINDOW=2240x1270
bash tests/run.sh --visual
```

Check `ready.png`, `beacon.png`, `changed.png` and `error.png`. The initial tower is red. After a source edit it is taller and blue. The error view should show the same blue model, a source location and the undefined name. The normal success case must resume in the original editor process. The driver compares every lighthouse transform, material and camera framing with version 1 (`beacon-text.png`). It also captures `city.png`, `city-large.png` and `city-palette.png` after opening the city and moving its sliders.

## Measure saves

```sh
FTLC_SAMPLE_COUNT=15 bash tests/run.sh --visual
```

This runs a separate timing scenario after the first two successful builds. Each sample changes the tower height in C++, writes the file and waits for the corresponding value in the editor UI. `save_to_preview_ms` includes polling, debounce, rebuilding, execution and updating the preview data. It excludes physical display latency. Run the full default suite separately.

## Benchmark large scenes

Run in a graphical session. Choose a new output directory for each run.

```sh
export FTLC_CAPTURE_DIR="$PWD/build/benchmark"
export FTLC_WINDOW=2240x1270
FTLC_BENCH_REPS=12 bash tests/run.sh --benchmark
```

The driver alternates one-shot (`once`) and reusable (`live`) programs across 1,000, 10,000 and 100,000 buildings. Each iteration edits the source, moves the height slider, then resets it. It verifies the actual number of instances and batches, the first building's height, the compilation count and process reuse. The final checks compare 32 colors in both wire formats with and without emission, exercise 1,024 colors at 100,000 instances and render a mixed scene of boxes, spheres, cylinders and triangles.

In `samples.jsonl`, use `repeat >= 0`, `colors == 8` and `mode` equal to `once` or `live` for the measured runs. Each row records microseconds from closing the saved file or delivering a control event to the updated model (`total_us`). `wait_us`, `build_us`, `run_us` and `apply_us` divide this interval at session phase changes. `gap_us` is the longest observed interval between editor process callbacks in that attempt. It can include unrelated editor work. These measurements exclude physical presentation latency. Screenshots and rendering counts are captured separately, outside the timed interval.

## Measure startup separately

```sh
export FTLC_CAPTURE_DIR="$PWD/build/startup"
export FTLC_WINDOW=2240x1270
FTLC_BENCH_REPS=12 bash tests/run.sh --startup
```

The driver alternates a changed multiplier (`edit=logic`) and a decimal passed by `FTLC_LIVE` (`edit=value`). Each pair produces the same height at the same instance count. One warm-up per combination is marked `repeat=-1`. The process prints and flushes a short marker on entry to `main`. No process is kept alive across source saves. Slider-only changes are a separate benchmark.

`first_us` starts in the launch worker immediately before the OS call and ends at the first observed output. It includes pipe polling. `spawn_us` is the time until the OS launch call returns. `child_us` covers the full request through decoding, and `compiler_us` covers the build worker including executable selection. These intervals overlap, so do not add them together. `reused` refers to an identical file on disk. The row also records the entire `total_us` from closing the edited file until the model and panel are updated. For a second series use a fresh directory and a distinct `FTLC_BENCH_OFFSET`, for example 25.

## Packaging

```sh
bash tests/package.sh
```

The script exports an installable plugin and a standalone demo from the current Git commit to `dist/`. It checks both archives and prints their SHA-256 checksums. No compiler or compiled game code is bundled.

## Native game steps

The default suite runs `tests/transport.gd` with real FTLC children. A test wrapper models a narrow nonblocking pipe, including a failed write before any bytes are sent and stalls between chunks. The test compares the bytes received by the native echo program, including split UTF-8, the 512-byte boundary and the maximum legal request. It also covers timeouts, a rejected probe with stderr, cancellation and a long slider update whose final value must reach the preview.

The default suite also runs `tests/runtime.gd` and `tests/play.gd`. The first test edits a C++ header, rejects broken builds and bad replies, retries a rejected first gameplay step, kills a stalled probe, runs a prebuilt program and checks child shutdown. The second instantiates the demo scene, presses Start and switches from forward to reverse motion while preserving the angle. Both require a disposable project. The [runtime guide](runtime.md) describes the manual check.

For a graphical check, set `FTLC_MOTION_CAPTURE` to an empty absolute directory and run `bash tests/run.sh --motion`. Inspect `stopped.png`, `motion.png`, `motion-error.png` and `reversed.png`. The driver also checks the direction from successive responses.
