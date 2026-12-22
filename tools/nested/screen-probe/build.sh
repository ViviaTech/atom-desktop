#!/bin/sh
# Build the nested tests' screen probe into DEST/kwin/effects/plugins (a scratch plugin folder, never the live one):
#   tools/nested/screen-probe/build.sh DEST
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dest="$1/kwin/effects/plugins"
work="${XDG_CACHE_HOME:-$HOME/.cache}/rice/nested/screen-probe"
cmake -S "$here" -B "$work" -G Ninja -Wno-dev -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$work" >/dev/null
mkdir -p "$dest"
cp "$work/atom_screen_probe.so" "$dest/"
