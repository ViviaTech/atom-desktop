#!/bin/sh
# Build Atom.Native and install it for this user (no root): ~/.local/lib/qt6/qml/Atom/Native.
# Rebuild after a Qt or KDE Frameworks upgrade, then restart plasmashell:
#   ~/.config/plasma-rice/pkg/atom-native/build.sh && systemctl --user restart plasma-plasmashell
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dest="${ATOM_QML_DEST:-$HOME/.local/lib/qt6/qml}/Atom"
cmake -S "$here" -B "$here/build" -G Ninja -Wno-dev -DCMAKE_BUILD_TYPE=Release -DCMAKE_EXPORT_COMPILE_COMMANDS=ON >/dev/null
cmake --build "$here/build"
# never install a library that can't load: plasmashell would lose every type of it at once
put() {     # MODULE LIBRARY
    from="$here/build/qml/Atom/$1"
    if ldd -r "$from/lib$2.so" 2>&1 | grep "undefined symbol"; then
        echo "lib$2.so has undefined symbols: not installed" >&2
        return 1
    fi
    mkdir -p "$dest/$1"
    # replace, not overwrite in place: a running plasmashell has the old .so mapped
    for f in qmldir "$2.qmltypes" "lib$2.so"; do
        [ -e "$from/$f" ] || continue
        cp "$from/$f" "$dest/$1/.$f.new"
        mv -f "$dest/$1/.$f.new" "$dest/$1/$f"
    done
    echo "installed: $dest/$1"
}
put Native atomnative
# (the settings of KDE's widgets: without them the rest works all the same)
if ! { [ -e "$here/build/qml/Atom/KdeWidgets/libatomkdewidgets.so" ] && put KdeWidgets atomkdewidgets; }; then rm -rf "$dest/KdeWidgets"; fi
