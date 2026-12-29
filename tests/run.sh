#!/bin/bash
# Run on a build host. Source edits happen only in a temporary copy.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
engine=${GODOT:-$(command -v godot)}
compiler=${FTLC:-$(command -v ftlc)}
test -x "$engine" && test -x "$compiler"
base=${TMPDIR:-/tmp}
scratch=$(mktemp -d "${base%/}/ftlc-live-tests.XXXXXXXX")
scratch=$(cd "$scratch" && pwd -P)
trap 'rm -rf -- "$scratch"' EXIT
export TMPDIR="$scratch/tmp/" HOME="$scratch/home" XDG_CACHE_HOME="$scratch/cache"
export FTLC="$compiler" FTLC_TEST_SANDBOX="$scratch/project with spaces"
export FTLC_FIXTURES="$scratch/fixtures"
mkdir -p "$TMPDIR" "$HOME" "$XDG_CACHE_HOME" "$FTLC_TEST_SANDBOX/addons/test_driver"
cd "$FTLC_TEST_SANDBOX"
cp "$root/project.godot" "$root/demo.tscn" "$root/demo.gd" .
cp -R "$root/addons/ftlc_live" addons/
driver=editor_probe
if [[ "${1:-}" == "--benchmark" || "${1:-}" == "--startup" ]]; then driver=benchmark; fi
cp "$root/tests/$driver.gd" addons/test_driver/probe.gd
cat > addons/test_driver/plugin.cfg <<'CONFIG'
[plugin]
name="Live Test Driver"
description="Runs only in an isolated test project"
author="FTLC Live contributors"
version="1"
script="probe.gd"
CONFIG
sed -e 's|ftlc_live/plugin.cfg")|ftlc_live/plugin.cfg", "res://addons/test_driver/plugin.cfg")|' project.godot > project.tmp
mv project.tmp project.godot
grep -q "test_driver/plugin.cfg" project.godot
run_checked() {
    local log="$scratch/$1.log" marker="$2"
    shift 2
    if ! "$engine" --no-header --path . "$@" >"$log" 2>&1 ||
       ! grep -q "^$marker" "$log" ||
       grep -Eq 'SCRIPT ERROR:|^ERROR:|^FAIL:|^WARNING: .*leaked' "$log"; then
        grep -E 'FAIL:|ERROR:|WARNING:|[.]gd:[0-9]|^PASS|^CHECK|^VISUAL' "$log" | tail -40 >&2 || true
        tail -c 700 "$log" >&2
        return 1
    fi
    grep -E '^PASS|^CHECK|^VISUAL' "$log"
}
if [[ "${1:-}" == "--motion" ]]; then
    : "${FTLC_MOTION_CAPTURE:?Set an absolute path for the screenshots}"
    [[ "$FTLC_MOTION_CAPTURE" == /* ]]
    mkdir -p "$FTLC_MOTION_CAPTURE"
    cp "$root/tests/play.gd" .
    run_checked play "PASS play" --position 14000,14000 --resolution 1024x660 --audio-driver Dummy --script res://play.gd
elif [[ "${1:-}" == "--visual" || "$driver" == benchmark ]]; then
    : "${FTLC_CAPTURE_DIR:?Set an absolute path for the screenshots}"
    [[ "$FTLC_CAPTURE_DIR" == /* ]]
    mkdir -p "$FTLC_CAPTURE_DIR"
    export FTLC_VISUAL=1
    export FTLC_BENCH_REPS="${FTLC_BENCH_REPS:-9}"
    mode="${1#--}"
    if [[ "$mode" == startup ]]; then export FTLC_BENCH_STARTUP=1; else export FTLC_BENCH_STARTUP=0; fi
    run_checked "$mode" "PASS $mode" --editor --single-window --resolution "${FTLC_WINDOW:-2160x1250}" --position 14000,14000 --audio-driver Dummy --quit-after 195000
else
    # A previously exported --motion destination must not make a headless
    # test wait for a frame_post_draw signal that will never arrive.
    unset FTLC_MOTION_CAPTURE
    export FTLC_VISUAL=0
    bash "$root/tests/fixtures.sh"
    cp "$root/tests/unit.gd" "$root/tests/packed.gd" "$root/tests/runtime.gd" "$root/tests/transport.gd" "$root/tests/play.gd" .
    run_checked unit "PASS unit" --headless --script res://unit.gd
    run_checked packed "PASS packed" --headless --script res://packed.gd
    run_checked transport "PASS transport" --headless --script res://transport.gd
    run_checked runtime "PASS runtime" --headless --script res://runtime.gd
    run_checked play "PASS play" --headless --script res://play.gd
    run_checked editor "PASS editor" --headless --editor --quit-after 14000
fi
