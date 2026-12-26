#!/bin/bash
# Live liquid glass in a nested Plasma (tools/nested/run.sh): KWin's atom_glass effect (pkg/atom-glass) draws
# a sheet's glass over a window behind it, from what KWin composited there, not from the wallpaper.
#
#   tools/nested/test-liveglass.sh [--off]
#
# Builds nothing: it takes the effect from pkg/atom-glass/build (./build.sh there, or cmake --build) and
# Atom.Native from ATOM_NESTED_QML (or the installed one). The shell reads its settings from $HOME: it gets a
# scratch HOME whose settings.json is the user's with the taskbar and the panels of Liquid glass (nothing of the user's is written).
# --off: the same without the effect (the glass falls back to the wallpaper picture), for a side-by-side.
# Shots in $N/out: live.png (the sheet open over the stripes window). Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
off=0; [ "${1:-}" = "--off" ] && off=1
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

# the effect, from its build tree, where KWin looks for effects
if [ $off = 0 ]; then
    so="$repo/pkg/atom-glass/build/atom_glass.so"
    [ -f "$so" ] || { echo "no $so: build pkg/atom-glass first"; exit 2; }
    mkdir -p "$t/plugins/kwin/effects/plugins"
    ln -s "$so" "$t/plugins/kwin/effects/plugins/atom_glass.so"
    export ATOM_NESTED_PLUGINS="$t/plugins"
fi
export QT_LOGGING_RULES="atom.glass.debug=true"

# the scratch HOME: the user's settings with a taskbar and panels of Liquid glass
mkdir -p "$t/home/.config/atom-plasma" "$t/home/.local"
python3 - "$HOME/.config/atom-plasma/settings.json" "$t/home/.config/atom-plasma/settings.json" <<'PY'
import json, sys
try:
    s = json.load(open(sys.argv[1]))
except Exception:
    s = {}
for place in ("taskbar", "panels"):
    s.setdefault(place, {})["material"] = "liquid"
json.dump(s, open(sys.argv[2], "w"))
PY
ln -s "$HOME/.local/lib" "$t/home/.local/lib"
echo "$t/home" > "$t/homedir"

cat > "$t/appletsrc" <<'A'
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][1][Applets][2]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][Applets][3]
immutability=1
plugin=org.kde.plasma.panelspacer

[Containments][1][Applets][4]
immutability=1
plugin=com.atom.test.islandb

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.shell

[Containments][1][General]
AppletOrder=2;3;4;5
A

# a window of loud stripes behind where the sheet opens: the glass must bend and blur THEM
cat > "$t/stripes.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true; width: 1500; height: 760; title: "stripes"; color: "black"
    Row {
        anchors.fill: parent
        Repeater {
            model: 30
            Rectangle {
                width: parent.width / 30; height: parent.height
                color: ["#ff2a2a", "#ffd21f", "#21d45a", "#1f8bff", "#c03cff"][index % 5]
            }
        }
    }
    Text { anchors.centerIn: parent; text: "LIVE"; font.pixelSize: 260; font.bold: true; color: "white" }
}
Q

cat > "$t/inner.sh" <<I
#!/bin/bash
source "\$ATOM_NESTED/env.sh"
echo "effect loaded: \$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass)" >> "\$N/out/probe.log"
export HOME=\$(cat "$t/homedir")
start_plasma 7
qml6 "$t/stripes.qml" >> "\$N/out/app.log" 2>&1 & app=\$!
for i in \$(seq 30); do grep -q "island a at" "\$L" && break; sleep 0.3; done
at() { grep "island \$1 at" "\$L" | tail -1 | sed -E 's/.*"x":([0-9.]+),"y":([0-9.]+),"width":([0-9.]+),"height":([0-9.]+).*/\1 \2 \3 \4/' | awk '{ printf "%d %d", \$1 + \$3 / 2, \$2 + \$4 / 2 }'; }
A=\$(at a)
sleep 1
mark "open a";  \$F move \$A click wait 1400; shot live
mark "close";   \$F key 1 wait 900; shot closed
mark end
kill \$app; stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 90 | tail -1)
L="$N/out/plasmashell.log"
K="$N/out/kwin.log"
fail=0
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "panel opened from island a"        'shell kind "demo"' "$L"
if [ $off = 0 ]; then
    check "KWin loaded the effect"            'effect loaded: true' "$N/out/probe.log"
    check "the sheet's glass went live"       'ATOM sheet live glass true' "$L"
    check "KWin got the sheet's glass"        'glass shapes 1' "$K"
    if grep "glass shapes" "$K" | grep -i "plasmashell" | tail -1 | grep -q "shapes 0"; then
        echo "ok   the glass went with the sheet"
    else
        echo "FAIL the glass stayed after the sheet closed"; fail=1
    fi
else
    check "no live glass without the effect"  'ATOM sheet live glass false' "$L"
fi
if grep -iE "atom.glass|GlassShape|liquid_glass|LiquidGlass" "$L" "$K" | grep -iE "warn|error|fail" | grep -v "glass shapes"; then fail=1; fi
if grep -E "^(qml: )?.*(Error|TypeError|ReferenceError)" "$L" | grep -v -i portal | grep -i -E "atom|shell|sheet|glass"; then fail=1; fi
echo "logs and shots: $N/out"
exit $fail
