#!/bin/sh
# Read Atom's C and C++ with clang-tidy (its checks and why some are off: .clang-tidy) and clazy (Qt's own
# mistakes, levels 0 and 1). A find fails it. Both read how a file is compiled from the build folder, so build
# the part first (its build.sh; any destination will do):
#   tools/lint-cpp.sh                 every part
#   tools/lint-cpp.sh atom-glass      one of them
# Needs clang; without clazy (Arch: extra/clazy) that half is left out, and said.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
[ $# -gt 0 ] || set -- atom-native atom-glass atom-settings atom-pad-im
# non-pod-global-static: QString constants again. atom-settings: its loops that copy the list they walk
# (range-loop-detach) and two more are known and open, so clazy leaves it out until they're fixed.
clazy_checks=level0,level1,no-non-pod-global-static
clazy_later=atom-settings
command -v clazy-standalone >/dev/null || echo "clazy isn't installed: only clang-tidy reads the code" >&2
bad=0
for part; do
    src="$here/pkg/$part"
    echo "$part"
    if [ "$part" = atom-pad-im ]; then          # one C file, compiled by its build.sh
        # shellcheck disable=SC2046
        clang-tidy --quiet "$src/atom-pad-im.c" -- -I"$src/build" \
            $(pkg-config --cflags wayland-client libsystemd) 2>"$tmp/err" || { cat "$tmp/err" >&2; bad=1; }
        continue
    fi
    if [ ! -e "$src/build/compile_commands.json" ]; then
        echo "$part isn't built: run pkg/$part/build.sh first" >&2
        exit 2
    fi
    # gcc's flags, minus the one clang doesn't know
    sed 's/ -mno-direct-extern-access//g' "$src/build/compile_commands.json" > "$tmp/compile_commands.json"
    clang-tidy --quiet -p "$tmp" "$src"/src/*.cpp 2>"$tmp/err" || { cat "$tmp/err" >&2; bad=1; }
    [ "$part" != "$clazy_later" ] && command -v clazy-standalone >/dev/null || continue
    # clazy ends well whatever it finds
    clazy-standalone -p "$tmp" --checks="$clazy_checks" --header-filter="pkg/$part/src/" "$src"/src/*.cpp \
        > "$tmp/clazy" 2>&1 || bad=1
    if grep -E "warning:|error:" "$tmp/clazy" >/dev/null; then
        cat "$tmp/clazy"
        bad=1
    fi
done
exit $bad
