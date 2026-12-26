#!/bin/sh
# Meta+Shift+W (net.local.rice-wallpapers.desktop): the Customize page, at the wallpaper, or at the place it's given (colours, look,
# "taskbar strip" ...: qml/Atom/customize/places.js). Said over D-Bus (Atom.Native Bus), so no Python starts for a key.
at="\"${1:-wall}\""
[ $# -gt 0 ] && shift
for p in "$@"; do at="$at,\"$p\""; done
qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post open "{\"panel\":\"customize\",\"args\":{\"at\":[$at]}}" >/dev/null
