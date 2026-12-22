#!/bin/bash
# The glass and the window materials on other kinds of screens (HDR, wide colours, a screen KWin dims) look as they do
# on an ordinary one. A nested KWin's screens are always plain sRGB, so an effect of the tests' own (screen-probe) has
# KWin draw the scene into a target described as such a screen, and saves the frame; here its colours are turned back
# into sRGB and held against the ordinary screen's.
#
#   tools/nested/test-glass-colours.sh [KIND ...]     (hdr hdr16 wide dim)
#
# Builds the probe; takes atom_glass.so from pkg/atom-glass/build. Frames as PNGs in $N/out (the last run's: they stay
# there). Exit 0 = all good.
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
export QT_LOGGING_RULES="atom.glass.debug=true"

# behind: strong colours, a ramp to white and stripes; in front: a see-through window
cat > "$t/scene.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true; width: 1600; height: 900; flags: Qt.FramelessWindowHint; color: "#404860"
    Grid {
        columns: 8
        Repeater {
            model: ["#ff0000", "#00ff00", "#0000ff", "#ffffff", "#ffe000", "#00c0c0", "#c000ff", "#202020"]
            Rectangle { width: 200; height: 300; color: modelData }
        }
    }
    Rectangle { y: 300; width: 1600; height: 300; gradient: Gradient { orientation: Gradient.Horizontal
        GradientStop { position: 0; color: "black" } GradientStop { position: 1; color: "white" } } }
    Row { y: 600; Repeater { model: 100; Rectangle { width: 16; height: 300; color: index % 2 ? "#e0a060" : "#205080" } } }
    Window { visible: true; width: 1100; height: 640; flags: Qt.FramelessWindowHint; color: "transparent" }
}
Q
cat > "$t/wear.py" <<'P'
import json, os, sys
kind, light = sys.argv[1], sys.argv[2] == "light"
o = {"material": "liquid", "mode": -1, "light": light, "opaque": False, "surface_lowest": "#e8e4f0" if light else "#101824",
     "surface_high": "#d0c8e0" if light else "#2a3448", "primary": "#c6aefd", "secondary": "#9aa5ce", "tertiary": "#e79182"}
if kind in ("pane", "card", "glass"):
    o["liquid"] = {"glass": kind}
elif kind == "clear":
    o.update(material="none", transparent=True)
elif kind != "off":
    o.update(material=kind, mode=0, opaque=True, grain=0.05)
path = os.environ["ATOM_WINDOW_MATERIALS"]
outputs = {} if kind == "off" else {"Virtual-0": o}
open(path + ".t", "w").write(json.dumps({"format": 1, "radius": 14, "fade": {"ms": 0}, "outputs": outputs}))
os.replace(path + ".t", path)
P
# ("off" first: the rest is held against it)
looks="off:dark clear:dark pane:dark pane:light card:dark card:light glass:dark glass:light solid:dark solid:light satin:dark aurora:light"
cat > "$t/inner.sh" <<I
#!/bin/bash
source "\$ATOM_NESTED/env.sh"
qml6 "$t/scene.qml" >> "\$N/out/scene.log" 2>&1 & S=\$!
sleep 2
for look in $looks; do
    python3 "$t/wear.py" "\${look%:*}" "\${look#*:}"; sleep 0.7
    touch "$t/frame.go"
    for i in \$(seq 50); do [ -f "$t/frame" ] && break; sleep 0.1; done
    mv "$t/frame" "$t/\$ATOM_PROBE_COLOR-\${look/:/-}"
done
kill \$S
I
chmod +x "$t/inner.sh"

fail=0
for kind in sdr "${@:-hdr hdr16 wide dim}"; do for k in $kind; do
    N=$(ATOM_PROBE_COLOR=$k "$here/run.sh" "$t/inner.sh" 60 | tail -1)
    if grep -iE "atom\.glass|kwin_opengl|screen-probe" "$N/out/kwin.log" | grep -iE "warn|error|fail|didn't build|couldn't"; then echo "FAIL $k: errors in KWin's log"; fail=1; fi
    python3 - "$here/screen-probe" "$t" "$N/out" "$k" $looks <<'P' || fail=1
import sys
from pathlib import Path
import numpy as np
sys.path.insert(0, sys.argv[1])
import frames
t, out, kind = Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4]
bad = 0
for look in (a.replace(":", "-") for a in sys.argv[5:]):
    seen = frames.shown(frames.load(t / f"{kind}-{look}"), kind)
    frames.png(seen, out / f"{kind}-{look}.png")
    ordinary = frames.load(t / f"sdr-{look}")
    if kind == "sdr":
        # (is there anything to compare: the window wears something)
        if look not in ("off-dark", "clear-dark") and np.abs(seen - frames.load(t / "sdr-off-dark")).max(2)[200:700, 300:1300].mean() < 0.02:
            print(f"FAIL {look} shows nothing"); bad = 1
        continue
    # (KWin's own conversion there and back isn't exact either, least of all for strong colours in 8 bits: "off" is
    # its share. The glass mixes and splits colours in other primaries, so it may be a few levels more off.)
    off = np.abs(np.clip(seen, 0, 1) - ordinary) * 255
    mean, most = off.mean(), np.percentile(off, 99)
    if look == "off-dark":
        own = mean, most
    ok = mean < own[0] + 0.6 and most < own[1] + 8
    bad |= not ok
    print(f"{'ok  ' if ok else 'FAIL'} {kind:5s} {look:13s} {mean:5.2f} levels off on average, 99% within {most:.1f}")
sys.exit(bad)
P
done; done
exit $fail
