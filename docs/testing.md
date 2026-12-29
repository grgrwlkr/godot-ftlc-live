# Verification

Run on a macOS build machine with Godot 4.8, FTLC and Bash available. The scripts use a disposable project with spaces in its path, a separate home and a temporary cache. They never edit the demo in the working checkout. Set `TMPDIR` to a writable local volume with executable support.

```sh
export GODOT="$(command -v godot)"
export FTLC="$(command -v ftlc)"
bash tests/run.sh
```

The default command runs parser and geometry checks followed by an isolated headless editor session. The driver opens the actual dock, selects the example, presses Start, edits files and checks the resulting geometry, stdout and parameter controls. It exercises failed builds, recovery, nested includes, rapid saves, scene changes, serialization, timeouts, output limits, cancellation and plugin shutdown.

## Inspect rendered frames

A graphical macOS session is required. Capture is limited to the plugin area in a test editor. It does not capture the desktop.

```sh
export FTLC_CAPTURE_DIR="$PWD/build/preview"
export FTLC_WINDOW=2240x1270
bash tests/run.sh --visual
```

Check `ready.png`, `beacon.png`, `changed.png` and `error.png`. The initial tower is red. After a source edit it is taller and blue. The error view should show the same blue model, a source location and the undefined name. The normal success case must resume in the original editor process.

## Measure saves

```sh
FTLC_SAMPLE_COUNT=15 bash tests/run.sh --visual
```

This runs a separate timing scenario after the first two successful builds. Each sample changes the tower height in C++, writes the file and waits for the corresponding value in the editor UI. `save_to_preview_ms` includes polling, debounce, rebuilding, execution and updating the preview data. It excludes physical display latency. Run the full default suite separately.

## Packaging

```sh
bash tests/package.sh
```

The script exports an installable plugin and a standalone demo from the current Git commit to `dist/`. It checks both archives and prints their SHA-256 checksums. No compiler or compiled game code is bundled.
