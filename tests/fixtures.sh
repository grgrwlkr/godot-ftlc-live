#!/bin/bash
# Exercise both SDK paths. Keep the binary fixtures outside the editor project.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
: "${FTLC_FIXTURES:?Set a private test output directory}"
mkdir -p "$FTLC_FIXTURES"
cd "$FTLC_FIXTURES"
args=(-I "$root/addons/ftlc_live/include" "$root/tests/frames.cpp")
if [[ "${1:-}" == "--sanitize" ]]; then
    compiler=(/usr/bin/clang++ -std=c++20 -Wall -Wextra -Wpedantic -Werror -O1 -g
              -fsanitize=address,undefined -fno-omit-frame-pointer)
    export UBSAN_OPTIONS=halt_on_error=1
else
    compiler=("${FTLC:?Set the FTLC path}" --cache=off -O0)
fi
"${compiler[@]}" -DFTLC_LIVE_BINARY=1 -DFTLC_LIVE_TEXT=1 "${args[@]}" -o text
"${compiler[@]}" -DFTLC_LIVE_BINARY=1 "${args[@]}" -o packed
./text mixed > mixed.txt
./packed mixed > mixed.bin
./packed 0 > empty.bin
./packed 32 16 > small.bin
./packed 34 17 > tinted.bin
./packed 100000 8 > large.bin
./packed 100000 1024 > many.bin
printf '@next 1 Height 1.5\n@next 2\n' | ./packed > stream.bin
for scenario in 100001 groups flat zero range nan infinite; do
    status=0
    ./packed "$scenario" > invalid.bin 2> reject.log || status=$?
    test "$status" = 1
    grep -q '^FTLC Live: ' reject.log
    test "$(wc -c < invalid.bin)" -eq 8
done
for request in '@next 2' '@next 1 bad' '@other 1'; do
    status=0
    printf '%s\n' "$request" | ./packed > rejected-stream.bin || status=$?
    test "$status" = 1
done
printf 'PASS C++ fixtures %s\n' "${compiler[0]##*/}"
