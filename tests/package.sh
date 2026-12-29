#!/bin/bash
# Package only tracked source files from the requested commit.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
revision=$(git rev-parse --verify HEAD)
base=${TMPDIR:-/tmp}
stage=$(mktemp -d "${base%/}/ftlc-live-pack.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
export COPYFILE_DISABLE=1
mkdir -p "$stage/addon" "$stage/demo" "$root/dist"
git archive "$revision" addons/ftlc_live LICENSE project.godot demo.tscn demo.gd demo.gd.uid README.md docs DECISIONS.md | tar -xf - -C "$stage/demo"
cp -R "$stage/demo/addons" "$stage/addon/"
cp "$stage/demo/LICENSE" "$stage/addon/addons/ftlc_live/LICENSE.txt"
for variant in addon demo; do
    name=ftlc-live-godot
    if [[ $variant = demo ]]; then name=ftlc-live-demo; fi
    (
        cd "$stage/$variant"
        test -s addons/ftlc_live/plugin.cfg
        test -s addons/ftlc_live/include/ftlc_live.hpp
        test -s addons/ftlc_live/include/ftlc_tick.hpp
        test -s addons/ftlc_live/include/ftlc_values.hpp
        test -s addons/ftlc_live/runtime.gd
        test -s addons/ftlc_live/internal/step_channel.gd
        test -s addons/ftlc_live/internal/pipe_writer.gd
        test -s addons/ftlc_live/examples/motion.cpp
        test -s addons/ftlc_live/include/ftlc_live_binary.hpp
        test -s addons/ftlc_live/internal/packed_frame.gd
        test -s addons/ftlc_live/internal/program_cache.gd
        test -s addons/ftlc_live/internal/tinted_glow.gdshader
        test -s addons/ftlc_live/examples/beacon.cpp
        test -s addons/ftlc_live/examples/city.cpp
        find . -type f -print | sed 's|^\./||' | LC_ALL=C sort | zip -q -X "$stage/$name.zip" -@
        unzip -tq "$stage/$name.zip"
        if unzip -Z1 "$stage/$name.zip" | grep -E '(^/|(^|/)\.\.?/|(^|/)\.godot/|^__MACOSX|\.DS_Store|\.(dylib|exe|o|so)$)'; then
            echo 'Unexpected archive member' >&2
            exit 1
        fi
    )
    mv "$stage/$name.zip" "dist/$name.zip"
done
cd dist
shasum -a 256 ftlc-live-godot.zip ftlc-live-demo.zip >SHA256SUMS
shasum -a 256 -c SHA256SUMS
printf 'Packaged commit %s\n' "$revision"
