#!/bin/sh
# Build Atom's live glass (the KWin effect atom_glass: Liquid Glass over the live screen) and install it for this
# user (no root): ~/.local/lib/qt6/plugins/kwin/effects/plugins/atom_glass.so. KWin finds it there through
# QT_PLUGIN_PATH, set by plasma-kwin_wayland.service.d/atom.conf (`rice.py install` writes it); it loads at the
# next login. KWin refuses an effect built for another KWin version (logged, nothing breaks: the glass goes back
# to reading the wallpaper); after a KWin upgrade displayd runs this by itself (atom/builds.py). try.sh first runs the
# new one in a KWin of its own, and it keeps itself off when it still takes KWin down (src/guard.h).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dest="${ATOM_PLUGIN_DEST:-$HOME/.local/lib/qt6/plugins}/kwin/effects/plugins"
cmake -S "$here" -B "$here/build" -G Ninja -Wno-dev -DCMAKE_BUILD_TYPE=Release -DCMAKE_EXPORT_COMPILE_COMMANDS=ON >/dev/null
cmake --build "$here/build"
so="$here/build/atom_glass.so"
# KWin only logs a plugin that can't load, but it's still a dead install: keep the last good one instead
if ldd -r "$so" 2>&1 | grep "undefined symbol"; then
    echo "atom_glass.so has undefined symbols: not installed" >&2
    exit 1
fi
# KWin loads it at every login, so one that takes KWin down must not get there
"$here/try.sh" "$so" || { echo "atom_glass.so makes KWin crash: not installed" >&2; exit 1; }
mkdir -p "$dest"
# replace, not overwrite in place: a running KWin has the old one mapped
cp "$so" "$dest/.atom_glass.so.new"
mv -f "$dest/.atom_glass.so.new" "$dest/atom_glass.so"
echo "installed: $dest/atom_glass.so (loads at the next login)"
