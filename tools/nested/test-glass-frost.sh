#!/bin/bash
# The frost of a big glass is drawn ahead, smaller, for the part a frame repaints (pkg/atom-glass/src/painter.h). Drawn
# piece by piece it must be the same picture as drawn whole, and stand still while what's behind it moves.
#
#   tools/nested/test-glass-frost.sh
#
# Builds screen-probe (it saves the frames); takes atom_glass.so from pkg/atom-glass/build. Exit 0 = all good.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
so="$repo/pkg/atom-glass/build/atom_glass.so"
[ -f "$so" ] || { echo "no $so: build pkg/atom-glass first" >&2; exit 2; }
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
"$here/screen-probe/build.sh" "$t/plugins"
ln -s "$so" "$t/plugins/kwin/effects/plugins/atom_glass.so"
export ATOM_NESTED_PLUGINS="$t/plugins" ATOM_WINDOW_MATERIALS="$t/window-materials.json" ATOM_PROBE_GRAB="$t/frame"
export ATOM_PROBE_COLOR=sdr QT_LOGGING_RULES="atom.glass.debug=true"

# behind: text and stripes, as far along as $t/at says; a glass window; over it, smaller ones that blink
cat > "$t/scene.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    id: scene
    readonly property string dir: Qt.application.arguments[Qt.application.arguments.length - 1]
    property int at: 0
    property bool blink: false
    function read(name) { const x = new XMLHttpRequest(); x.open("GET", "file://" + dir + "/" + name, false); x.send(); return x.responseText.trim() }
    visible: true; width: 1600; height: 900; flags: Qt.FramelessWindowHint; color: "#404860"
    Item { x: scene.at
        Repeater { model: 40; Text { y: index * 22; color: index % 3 ? "white" : "#ffd060"; font.pixelSize: 15
            text: "the quick brown fox jumps over the lazy dog, line " + index + " ".repeat(6) + "and once more: the quick brown fox jumps over the lazy dog, and so on to the end of the line and past it" } }
        Repeater { model: 12; Rectangle { x: 700 + index * 40; y: 120; width: 20 - index; height: 300; color: index % 2 ? "#e03060" : "#30e0a0" } }
        Rectangle { x: 300; y: 480; width: 500; height: 200; color: "#2060ff" }
    }
    Timer { interval: 40; running: true; repeat: true; onTriggered: { scene.at = +scene.read("at"); scene.blink = scene.read("blink") === "1" } }
    Window { visible: true; width: 1100; height: 640; flags: Qt.FramelessWindowHint; color: "transparent" }
    component Over: Window { visible: scene.blink; flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus; color: "transparent"
        Rectangle { id: dot; width: 9; height: 9; color: "white"; opacity: 0
            SequentialAnimation on opacity { running: scene.blink; loops: 6; NumberAnimation { to: 1; duration: 60 } NumberAnimation { to: 0; duration: 60 } } } }
    Over { width: 203; height: 151 }
    Over { width: 77; height: 333 }
    Over { width: 1001; height: 31 }
}
Q
cat > "$t/wear.py" <<'P'
import json, os, sys
o = {"material": "liquid", "mode": -1, "light": False, "opaque": False, "surface_lowest": "#101824", "surface_high": "#2a3448",
     "primary": "#c6aefd", "secondary": "#9aa5ce", "tertiary": "#e79182",
     "liquid": {"glass": sys.argv[1], "frost": float(sys.argv[2]), "amount": 0}}
path = os.environ["ATOM_WINDOW_MATERIALS"]
open(path + ".t", "w").write(json.dumps({"format": 1, "radius": 14, "fade": {"ms": 0}, "exclude": [], "outputs": {"Virtual-0": o}}))
os.replace(path + ".t", path)
P
looks="card:1.5 card:3 card:6 card:24 pane:10.25 pane:24 glass:8"
cat > "$t/inner.sh" <<I
#!/bin/bash
source "\$ATOM_NESTED/env.sh"
grab() { echo "\$2" > "$t/frame.go"; for i in \$(seq 50); do [ -f "$t/frame" ] && break; sleep 0.1; done; mv "$t/frame" "$t/\$1"; }
echo 0 > "$t/at"; echo 0 > "$t/blink"
python3 "$t/wear.py" card 3
QML_XHR_ALLOW_FILE_READ=1 qml6 "$t/scene.qml" -- "$t" >> "\$N/out/scene.log" 2>&1 & S=\$!
sleep 2
for look in $looks; do
    python3 "$t/wear.py" "\${look%:*}" "\${look#*:}"; sleep 0.7
    echo 1 > "$t/blink"; sleep 1.2; grab "\$look-pieces" "as it is"; grab "\$look-whole" all
    echo 0 > "$t/blink"; sleep 0.3
    for at in 0 1 2 3 4; do echo \$at > "$t/at"; sleep 0.25; grab "\$look-\$at" all; done
    echo 0 > "$t/at"; sleep 0.2
done
kill \$S
I
chmod +x "$t/inner.sh"

fail=0
N=$("$here/run.sh" "$t/inner.sh" 90 | tail -1)
if grep -iE "atom\.glass|kwin_opengl|screen-probe" "$N/out/kwin.log" | grep -iE "warn|error|fail|didn't build|couldn't"; then echo "FAIL errors in KWin's log"; fail=1; fi
python3 - "$here/screen-probe" "$t" "$N/out" $looks <<'P' || fail=1
import sys
from pathlib import Path
import numpy as np
sys.path.insert(0, sys.argv[1])
import frames
t, out = Path(sys.argv[2]), Path(sys.argv[3])
bad = 0
for look in sys.argv[4:]:
    whole = frames.load(t / f"{look}-whole") * 255
    pieces = frames.load(t / f"{look}-pieces") * 255
    frames.png(whole / 255, out / f"{look.replace(':', '-')}.png")
    apart = np.abs(whole - pieces)
    # (inside the glass, away from its rim, moved back)
    inside = [frames.load(t / f"{look}-{k}")[280:620, 420 + k:1180 + k] * 255 for k in range(5)]
    swing = np.ptp(np.stack(inside), axis=0)
    ok = apart.max() <= 1.01 and swing.mean() < 1 and np.percentile(swing, 99) <= 4.01
    bad |= not ok
    print(f"{'ok  ' if ok else 'FAIL'} {look:10s} in pieces: {apart.max():.0f} levels off at most; moving behind: swings {swing.mean():.2f} on average, 99% within {np.percentile(swing, 99):.0f}")
sys.exit(bad)
P
exit $fail
