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
check_values() {
    local name=$1 source rc=0
    shift
    source="$root/addons/ftlc_live/examples/$name.cpp"
    "${compiler[@]}" -I "$root/addons/ftlc_live/include" -DFTLC_LIVE_BINARY=1 "$source" -o literal
    "${compiler[@]}" -I "$root/addons/ftlc_live/include" -DFTLC_LIVE_BINARY=1 -DFTLC_LIVE_VALUES=1 "$source" -o values
    ./literal </dev/null > literal.bin
    ./values "$@" </dev/null > supplied.bin
    cmp literal.bin supplied.bin
    ./values </dev/null > invalid.bin 2> reject.log || rc=$?
    test "$rc" = 1
    grep -q 'missing or invalid value' reject.log
}
check_values beacon @TowerHeight 4.6 @Stripe 0xe64b38
check_values city @BuildingCount 10000 @PaletteSize 8 @Scale 1.0 @Emission 0.0
"${compiler[@]}" -I "$root/addons/ftlc_live/include" "$root/tests/steps.cpp" -o steps
printf '0 small\n1 text\n' | ./steps > steps.txt
printf '0 small\n1 text\n' | cmp - steps.txt
"${compiler[@]}" -I "$root/addons/ftlc_live/include" "$root/addons/ftlc_live/examples/motion.cpp" -o motion
printf '0 0 0.25\n1 0.5 0.5\n' | ./motion > motion.txt
printf '0 0.5\n1 1.5\n' | cmp - motion.txt
"${compiler[@]}" -DFTLC_LIVE_BINARY=1 -I "$root/addons/ftlc_live/include" "$root/addons/ftlc_live/examples/motion.cpp" -o motion-hint
./motion-hint </dev/null | grep -q 'Press Play'
for request in '1 0 0' '0 invalid' '0 1 nan' '0 1' '0 1 2 extra'; do
    status=0
    printf '%s\n' "$request" | ./motion > reject.txt || status=$?
    test "$status" = 1
    test ! -s reject.txt
done
printf 'PASS C++ fixtures %s\n' "${compiler[0]##*/}"
