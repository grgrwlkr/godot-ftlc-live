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

## Packaging

```sh
bash tests/package.sh
```

The script exports an installable plugin and a standalone demo from the current Git commit to `dist/`. It checks both archives and prints their SHA-256 checksums. No compiler or compiled game code is bundled.
