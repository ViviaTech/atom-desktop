#!/bin/bash
# Window material underlays in a nested KWin (tools/nested/run.sh): KWin's atom_glass effect (pkg/atom-glass)
# draws each output's chosen material from window-materials.json (ATOM_WINDOW_MATERIALS) behind translucent
# app windows: the built-in materials compiled into the effect (by an older contract's mode, and by id), and
# materials people add, compiled at runtime from the GLSL file the contract names (qml/Atom/materials/README.md).
#
#   tools/nested/test-window-material.sh
#
# Builds nothing: takes atom_glass.so from pkg/atom-glass/build (build with ATOM_PLUGIN_DEST=<scratch>
# pkg/atom-glass/build.sh or cmake --build pkg/atom-glass/build).
# Shots in $N/out: mode-0.png, mode-1.png, mode-2.png, mode-3.png, mode-4.png, mode-off.png, excluded.png,
# liquid.png (Liquid glass: a liquid glass card under the window), and with the test window asking for KWin's
# blur: off-blur.png, liquid-blur.png (the glass bends the sharp picture, not the blur); by id: id-matte.png;
# added materials: user-ember.png (docs/examples/materials/ember), user-split.png (one reading both pictures),
# broken.png (a shader that doesn't build: nothing drawn, KWin carries on), user-after.png (and back).
# Exit 0 = all good.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)

so="$repo/pkg/atom-glass/build/atom_glass.so"
[ -f "$so" ] || { echo "no $so: build pkg/atom-glass first" >&2; exit 2; }

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

mkdir -p "$t/plugins/kwin/effects/plugins" "$t/cache"
ln -s "$so" "$t/plugins/kwin/effects/plugins/atom_glass.so"
export ATOM_NESTED_PLUGINS="$t/plugins"
export XDG_CACHE_HOME="$t/cache"
export ATOM_WINDOW_MATERIALS="$t/window-materials.json"
export QT_LOGGING_RULES="atom.glass.debug=true"

# Generate two asymmetric 1600x900 test pictures (top/bottom halves with distinct primaries to verify both
# texture sampling, RGB channel order, and upright Y orientation).
python3 - "$t/frost.jpg" "$t/sharp.jpg" <<'PY'
import sys
from PIL import Image

def make(path, top_rgb, bot_rgb):
    img = Image.new("RGB", (1600, 900), top_rgb)
    bot = Image.new("RGB", (1600, 450), bot_rgb)
    img.paste(bot, (0, 450))
    img.save(path, "JPEG", quality=95)

make(sys.argv[1], (32, 224, 64), (224, 32, 64))    # frost: green top, crimson bottom
make(sys.argv[2], (224, 32, 224), (32, 224, 192))  # sharp: magenta top, teal bottom
PY

# Materials people add, built for KWin as `rice.py material add` builds them: the example (Ember, opaque) and a
# wallpaper material reading both pictures (frost on the left half, the sharp wallpaper on the right), plus one
# that doesn't compile.
mkdir -p "$t/split"
cat > "$t/split/material.json" <<'J'
{"format": 1, "name": "Split", "kind": "wallpaper", "inputs": ["frost", "wallpaper"]}
J
cat > "$t/split/material.glsl" <<'G'
vec4 atomMaterial(AtomMaterial m) {
    return vec4(m.uv.x < 0.5 ? atomFrost(m.uv) : atomWallpaper(m.uv), 1.0);
}
G
REPO="$repo" python3 - "$t" <<'PY'
import os, sys
from pathlib import Path
sys.path.insert(0, os.environ["REPO"])
from atom import material_kit as kit
t = Path(sys.argv[1])
for name, src in (("ember", Path(os.environ["REPO"]) / "docs/examples/materials/ember"), ("split", t / "split")):
    mat = kit.read(src)
    (t / f"{name}.kwin.frag").write_text(kit.kwin(kit.compose(mat["id"], mat["manifest"], mat["glsl"])))
(t / "broken.kwin.frag").write_text("void main() { this is not glsl }\n")
PY

# Full-screen opaque striped backdrop window (must be hidden under front window in modes 0..4, visible in -1).
cat > "$t/stripes.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true
    width: 1600
    height: 900
    flags: Qt.FramelessWindowHint
    title: "stripes"
    color: "black"
    Row {
        anchors.fill: parent
        Repeater {
            model: 40
            Rectangle {
                width: parent.width / 40
                height: parent.height
                color: index % 2 === 0 ? "#ffe000" : "#0040ff"
            }
        }
    }
}
Q

# Half-transparent normal window over the stripes (spans across y=450 so both halves of the picture show).
# While blur-flag says 1 it asks KWin for a blur behind it (Atom.Native BlurBehind, as Darkly does for Dolphin).
cat > "$t/front.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    id: win
    visible: true
    width: 720
    height: 640
    flags: Qt.FramelessWindowHint
    title: "material-front"
    // (steps of colour nobody sees: new frames commit the blur request, which goes out after the switch's frame)
    color: blurred && tick ? "#80202031" : "#80202030"
    property bool blurred: false
    property bool tick: false
    Timer { interval: 120; running: win.blurred; repeat: true; onTriggered: win.tick = !win.tick }
    Timer {
        interval: 150; running: true; repeat: true
        onTriggered: {
            const x = new XMLHttpRequest()
            x.open("GET", Qt.resolvedUrl("blur-flag"), false)
            x.send()
            win.blurred = (x.responseText || "").trim() === "1"
        }
    }
    Loader { active: win.blurred; source: "blur.qml"; onLoaded: item.window = win }
}
Q
cat > "$t/blur.qml" <<'Q'
import QtQuick
import Atom.Native
Item {
    id: b
    property var window: null
    BlurBehind { window: b.window; shapes: b.window ? [{ x: 0, y: 0, width: b.window.width, height: b.window.height, radius: 0 }] : [] }
}
Q
echo 0 > "$t/blur-flag"

cat > "$t/write_contract.py" <<'PY'
import json
import os
import sys
from pathlib import Path

out_path = Path(sys.argv[1])
connector = sys.argv[2]
what = sys.argv[3]
liquid = what == "liquid"
# "id:NAME": a built-in by id with its pictures by name (frost, wallpaper), as rice.py writes it now;
# "user:FILE": a material someone added (its KWin GLSL); a number: an older contract's mode
by_id = what[3:] if what.startswith("id:") else None
user = what[5:] if what.startswith("user:") else None
mode = -1 if (liquid or user) else {"matte": 3, "none": 4}.get(by_id, 0) if by_id else int(what)
picture = sys.argv[4]
extra_exclude = sys.argv[5:]

looks = {
    0: ("solid", 0.0, 0.0),
    1: ("satin", 0.0, 0.075),
    2: ("aurora", 0.08, 0.0),
    3: ("matte", 0.34, 0.05),
    4: ("none", 0.20, 0.0),
    -1: ("clear", 0.0, 0.0),
}
mat_name, veil, grain = looks[mode]
contract = {
    "format": 1,
    "radius": 14,
    "exclude": ["atom-settings", "org.kde.plasmashell", "plasmashell"] + extra_exclude,
    "outputs": {
        connector: {
            "material": mat_name,
            "mode": mode,
            "light": False,
            "veil": veil,
            "grain": grain,
            "picture": picture,
            "surface_lowest": "#101824",
            "surface_high": "#2a3448",
            "primary": "#c6aefd",
            "secondary": "#9aa5ce",
            "tertiary": "#e79182",
        }
    },
}
out = contract["outputs"][connector]
if by_id:
    out.pop("picture")
    out["material"] = by_id
    out["frost"], out["wallpaper"] = picture.split(",")
if user:
    out["material"] = Path(user).name.split(".")[0]
    out["shader"] = user
    out["veil"], out["grain"] = 0.1, 0.0
    out["params"] = [0.9, 0.8, 0.0, 0.0]
    if "," in picture:
        out["frost"], out["wallpaper"] = picture.split(",")
if liquid:
    sys.path.insert(0, os.environ["REPO"])
    from atom.materials import WINDOW_LIQUID
    contract["outputs"][connector]["material"] = "liquid"
    contract["outputs"][connector]["liquid"] = dict(WINDOW_LIQUID)
tmp = out_path.with_suffix(".json.tmp")
tmp.write_text(json.dumps(contract, indent=2) + "\n")
os.replace(tmp, out_path)
PY

cat > "$t/inner.sh" <<I
#!/bin/bash
set -u
source "\$ATOM_NESTED/env.sh"

# Discover the nested virtual output's connector name (e.g. Virtual-0 or Virtual-1).
OUT_NAME=\$(kscreen-doctor -o 2>/dev/null | sed -E 's/\x1b\[[0-9;]*m//g' | awk '/Output:/ {print \$3; exit}')
[ -n "\$OUT_NAME" ] || OUT_NAME="Virtual-0"
echo "output: \$OUT_NAME" >> "\$N/out/probe.log"
echo "effect loaded: \$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass)" >> "\$N/out/probe.log"

qml6 "$t/stripes.qml" >> "\$N/out/stripes.log" 2>&1 &
STRIPES_PID=\$!
sleep 1.2

qml6 "$t/front.qml" >> "\$N/out/front.log" 2>&1 &
FRONT_PID=\$!
sleep 1.2

set_mode() {
    python3 "$t/write_contract.py" "\$ATOM_WINDOW_MATERIALS" "\$OUT_NAME" "\$1" "\$2" "\${@:3}"
    sleep 0.5
}

set_mode 0 ""
shot mode-0

set_mode 1 ""
shot mode-1

set_mode 2 ""
shot mode-2

set_mode 3 "$t/frost.jpg"
shot mode-3

set_mode 4 "$t/sharp.jpg"
shot mode-4

set_mode -1 ""
shot mode-off

set_mode liquid ""
sleep 0.3
shot liquid

# the test window asks for KWin's blur (as Darkly does for Dolphin; better-blur force-blurs some apps the same
# way): the glass must bend the sharp picture, not the blur
echo "blur loaded: \$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded blur)" >> "\$N/out/probe.log"
echo 1 > "$t/blur-flag"
set_mode -1 ""
sleep 0.6
shot off-blur
set_mode liquid ""
sleep 0.5
shot liquid-blur
echo 0 > "$t/blur-flag"
sleep 0.4

# a built-in by id, its picture by name (no legacy "picture" key)
set_mode id:matte "$t/frost.jpg,"
shot id-matte

# materials people add: compiled at runtime from the file the contract names
set_mode "user:$t/ember.kwin.frag" ""
shot user-ember
set_mode "user:$t/split.kwin.frag" "$t/frost.jpg,$t/sharp.jpg"
shot user-split
set_mode "user:$t/broken.kwin.frag" ""
shot broken
echo "effect loaded after broken: \$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass)" >> "\$N/out/probe.log"
set_mode "user:$t/ember.kwin.frag" ""
shot user-after

# Also verify exclude list hides the underlay for the test window's resource name/class (qml).
set_mode 0 "" qml qml6 front.qml
shot excluded

kill "\$FRONT_PID" "\$STRIPES_PID" 2>/dev/null || true
wait "\$FRONT_PID" "\$STRIPES_PID" 2>/dev/null || true
I
chmod +x "$t/inner.sh"

N=$("$here/run.sh" "$t/inner.sh" 60 | tail -1)
K="$N/out/kwin.log"
fail=0

check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "KWin loaded atom_glass" 'effect loaded: true' "$N/out/probe.log"

check "KWin kept atom_glass after a broken material" 'effect loaded after broken: true' "$N/out/probe.log"
check "the broken material said why" "broken.kwin.frag.*didn't build" "$K"
if grep -iE "atom\.glass" "$K" | grep -v "broken.kwin.frag" | grep -iE "warn|error|fail|didn't build|couldn't"; then
    echo "FAIL atom.glass logged warnings/errors"
    fail=1
fi

python3 - "$N/out" <<'PY' || fail=1
import sys
from pathlib import Path
from PIL import Image

out = Path(sys.argv[1])
imgs = {}
for name in ("mode-0", "mode-1", "mode-2", "mode-3", "mode-4", "mode-off", "excluded", "liquid", "off-blur", "liquid-blur",
             "id-matte", "user-ember", "user-split", "broken", "user-after"):
    p = out / f"{name}.png"
    assert p.exists(), f"missing screenshot {p}"
    imgs[name] = Image.open(p).convert("RGB")

W, H = imgs["mode-0"].size
assert (W, H) == (1600, 900), f"unexpected shot size {(W, H)}"

# Locate the front translucent window from where mode-0 differs from mode-off.
p0 = imgs["mode-0"].load()
po = imgs["mode-off"].load()
xs, ys = [], []
for y in range(0, H, 2):
    for x in range(0, W, 2):
        r0, g0, b0 = p0[x, y]
        ro, go, bo = po[x, y]
        if abs(r0 - ro) + abs(g0 - go) + abs(b0 - bo) > 25:
            xs.append(x)
            ys.append(y)

assert xs and ys, "mode-0 and mode-off screenshots are identical (underlay did not draw!)"
x0, x1 = min(xs), max(xs)
y0, y1 = min(ys), max(ys)
bw, bh = x1 - x0, y1 - y0
print(f"ok   located front window underlay rect: ({x0},{y0})-({x1},{y1}) size={bw}x{bh}")
assert 660 <= bw <= 760 and 580 <= bh <= 680, f"unexpected underlay box size {bw}x{bh}"

# Helper: measure horizontal alternating-stripe contrast across a horizontal band inside the window.
# Stripes are 40px wide yellow (#ffe000) vs blue (#0040ff), so comparing x vs x+40 shows huge R-B swing
# when stripes bleed through, and near-zero when hidden.
def stripe_contrast(img, rx0, ry0, rx1, ry1):
    px = img.load()
    diffs = []
    for y in range(ry0, ry1, 8):
        for x in range(rx0, rx1 - 40, 8):
            r1, _, b1 = px[x, y]
            r2, _, b2 = px[x + 40, y]
            diffs.append(abs((r1 - b1) - (r2 - b2)))
    return sum(diffs) / max(len(diffs), 1)

def mean_rgb(img, rx0, ry0, rx1, ry1):
    px = img.load()
    sr = sg = sb = n = 0
    for y in range(ry0, ry1, 4):
        for x in range(rx0, rx1, 4):
            r, g, b = px[x, y]
            sr += r; sg += g; sb += b; n += 1
    return (sr / n, sg / n, sb / n)

ix0, ix1 = x0 + 40, x1 - 40
iy0, iy1 = y0 + 40, y1 - 40

# 1. Mode -1 (live / off) MUST still show the loud yellow/blue stripes through the translucent window.
c_off = stripe_contrast(imgs["mode-off"], ix0, iy0, ix1, iy1)
print(f"info stripe contrast mode-off={c_off:.1f}")
assert c_off > 100.0, f"expected stripes visible in mode -1, got contrast {c_off:.1f}"
print("ok   mode -1 shows the stripes through the test window")

# 2. Modes 0, 1, 2 (solid, satin, aurora) MUST hide the stripes under the test window.
for m in ("mode-0", "mode-1", "mode-2"):
    cm = stripe_contrast(imgs[m], ix0, iy0, ix1, iy1)
    print(f"info stripe contrast {m}={cm:.1f}")
    assert cm < 25.0, f"expected stripes hidden in {m}, got contrast {cm:.1f}"
    print(f"ok   {m} hides the stripes under the test window")

# 3. Outside the front window, stripes must remain untouched in mode-0.
ox0 = 40 if x0 > 200 else x1 + 40
ox1 = ox0 + 200
c_out = stripe_contrast(imgs["mode-0"], ox0, 100, ox1, 300)
assert c_out > 200.0, f"expected stripes untouched outside front window, got contrast {c_out:.1f}"
print(f"ok   stripes untouched outside front window (contrast={c_out:.1f})")

# 4. Mode 3 (frost) MUST hide stripes and show frost.jpg (green top y<450, crimson bottom y>=450).
c_m3 = stripe_contrast(imgs["mode-3"], ix0, iy0, ix1, iy1)
assert c_m3 < 25.0, f"expected stripes hidden in mode-3, got contrast {c_m3:.1f}"
top_y0, top_y1 = max(iy0, 20), min(430, iy1)
bot_y0, bot_y1 = max(470, iy0), min(H - 20, iy1)
assert top_y1 > top_y0 + 20 and bot_y1 > bot_y0 + 20, f"front window didn't span y=450: y={y0}..{y1}"
m3_top = mean_rgb(imgs["mode-3"], ix0, top_y0, ix1, top_y1)
m3_bot = mean_rgb(imgs["mode-3"], ix0, bot_y0, ix1, bot_y1)
print(f"info mode-3 mean RGB top={tuple(round(v,1) for v in m3_top)} bot={tuple(round(v,1) for v in m3_bot)}")
assert m3_top[1] > m3_top[0] + 30 and m3_top[1] > m3_top[2] + 20, f"mode-3 top not green (orientation/channel?): {m3_top}"
assert m3_bot[0] > m3_bot[1] + 30 and m3_bot[0] > m3_bot[2] + 10, f"mode-3 bottom not crimson: {m3_bot}"
print("ok   mode 3 shows frost.jpg upright with stripes hidden")

# 5. Mode 4 (sharp) MUST hide stripes and show sharp.jpg (magenta top y<450, teal bottom y>=450).
c_m4 = stripe_contrast(imgs["mode-4"], ix0, iy0, ix1, iy1)
assert c_m4 < 25.0, f"expected stripes hidden in mode-4, got contrast {c_m4:.1f}"
m4_top = mean_rgb(imgs["mode-4"], ix0, top_y0, ix1, top_y1)
m4_bot = mean_rgb(imgs["mode-4"], ix0, bot_y0, ix1, bot_y1)
print(f"info mode-4 mean RGB top={tuple(round(v,1) for v in m4_top)} bot={tuple(round(v,1) for v in m4_bot)}")
assert m4_top[0] > m4_top[1] + 35 and m4_top[2] > m4_top[1] + 35, f"mode-4 top not magenta: {m4_top}"
assert m4_bot[1] > m4_bot[0] + 35 and m4_bot[2] > m4_bot[0] + 20, f"mode-4 bottom not teal: {m4_bot}"
print("ok   mode 4 shows sharp.jpg upright with stripes hidden")

# 6. Rounded corners: corner pixel (x0, y0) of the bounding box lies outside the r=14 arc, so mode-0 must
# match mode-off there (underlay never peeks out past a rounded window's corner).
d_corner = sum(abs(p0[x0, y0][i] - po[x0, y0][i]) for i in range(3))
assert d_corner < 15, f"underlay peeked out at rounded corner ({x0},{y0}): diff={d_corner}"
print(f"ok   rounded corner stays clear at ({x0},{y0}) (diff={d_corner})")

# 7. Exclude list: when front window's class/name is excluded, stripes show through again.
c_ex = stripe_contrast(imgs["excluded"], ix0, iy0, ix1, iy1)
print(f"info stripe contrast excluded={c_ex:.1f}")
assert c_ex > 100.0, f"expected excluded window to skip underlay, got contrast {c_ex:.1f}"
print("ok   exclude list skips the excluded window")

# 7b. A built-in by id, its frost by name: as mode 3 by number.
m_id = mean_rgb(imgs["id-matte"], ix0, top_y0, ix1, top_y1)
assert stripe_contrast(imgs["id-matte"], ix0, iy0, ix1, iy1) < 25.0, "id-matte let the stripes through"
assert abs(m_id[1] - m3_top[1]) < 6 and abs(m_id[0] - m3_top[0]) < 6, f"id-matte differs from mode 3: {m_id} vs {m3_top}"
print("ok   a built-in by id draws as by its old mode")

# 7c. Added materials, compiled at runtime: Ember (opaque) hides the stripes and glows warmer at the bottom
# than at the top; Split shows the frost on the left and the sharp wallpaper on the right, both upright.
c_em = stripe_contrast(imgs["user-ember"], ix0, iy0, ix1, iy1)
print(f"info stripe contrast user-ember={c_em:.1f}")
assert c_em < 25.0, f"Ember let the stripes through: {c_em:.1f}"
em_top, em_bot = mean_rgb(imgs["user-ember"], ix0, top_y0, ix1, top_y1), mean_rgb(imgs["user-ember"], ix0, bot_y0, ix1, bot_y1)
assert sum(em_bot) > sum(em_top) + 30, f"Ember's glow should rise from the bottom: top {em_top} bottom {em_bot}"
print("ok   an added material (Ember) draws under the window, compiled at runtime")
mx = (ix0 + ix1) // 2
sl_top = mean_rgb(imgs["user-split"], ix0, top_y0, ix0 + 60, top_y1)
sr_top = mean_rgb(imgs["user-split"], ix1 - 60, top_y0, ix1, top_y1)
print(f"info user-split left top={tuple(round(v) for v in sl_top)} right top={tuple(round(v) for v in sr_top)}")
assert sl_top[1] > sl_top[0] + 30, f"split's left (frost) top should be green: {sl_top}"
assert sr_top[0] > sr_top[1] + 35 and sr_top[2] > sr_top[1] + 35, f"split's right (wallpaper) top should be magenta: {sr_top}"
print("ok   an added material reads both pictures (frost and wallpaper), upright")

# 7d. A material that doesn't build draws nothing (the stripes show as with no material), and the next one draws.
c_br = stripe_contrast(imgs["broken"], ix0, iy0, ix1, iy1)
c_af = stripe_contrast(imgs["user-after"], ix0, iy0, ix1, iy1)
print(f"info stripe contrast broken={c_br:.1f} user-after={c_af:.1f}")
assert c_br > 100.0, f"a broken material should draw nothing: {c_br:.1f}"
assert c_af < 25.0, f"after a broken material, the next one should draw: {c_af:.1f}"
print("ok   a broken material draws nothing, and the next one draws again")

# 8. Liquid glass: what lies behind shows (tinted) and is bent at the rim. Per column, the mean R-B over the
# middle rows: in the middle the glass's picture follows mode-off's stripes (a tint: k * off + c), near the
# left and right rims the pull towards the centre moves them (far from that line).
def profile(img, xa, xb, ya, yb):
    px = img.load()
    out = []
    for x in range(xa, xb):
        acc = 0
        for y in range(ya, yb, 6):
            r, _, b = px[x, y]
            acc += r - b
        out.append(acc / len(range(ya, yb, 6)))
    return out

cy = (y0 + y1) // 2
ya, yb = cy - 80, cy + 80
cx = (x0 + x1) // 2
c_lq = stripe_contrast(imgs["liquid"], ix0, iy0, ix1, iy1)
print(f"info stripe contrast liquid={c_lq:.1f}")
assert c_lq > 25.0, f"expected what lies behind to show through liquid glass, got contrast {c_lq:.1f}"
mid_off = profile(imgs["mode-off"], cx - 160, cx + 160, ya, yb)
mid_lq = profile(imgs["liquid"], cx - 160, cx + 160, ya, yb)
n = len(mid_off)
mo, ml = sum(mid_off) / n, sum(mid_lq) / n
var = sum((a - mo) ** 2 for a in mid_off)
k = sum((a - mo) * (b - ml) for a, b in zip(mid_off, mid_lq)) / max(var, 1e-6)
c = ml - k * mo
def residual(xa, xb):
    po_, pl_ = profile(imgs["mode-off"], xa, xb, ya, yb), profile(imgs["liquid"], xa, xb, ya, yb)
    return (sum((b - (k * a + c)) ** 2 for a, b in zip(po_, pl_)) / len(po_)) ** 0.5
r_mid = residual(cx - 160, cx + 160)
r_rim = (residual(x0 + 3, x0 + 24) + residual(x1 - 24, x1 - 3)) / 2
print(f"info liquid tint fit k={k:.3f}; residual middle={r_mid:.1f} rim={r_rim:.1f}")
assert 0.05 < k < 0.8, f"liquid glass should show the stripes tinted (k={k:.3f})"
assert r_rim > 3 * max(r_mid, 2.0), f"no bend at the rim: residual rim {r_rim:.1f} vs middle {r_mid:.1f}"
print("ok   liquid glass shows what lies behind, bent at the rim")

# 9. With KWin's blur under the window, the glass still bends the sharp picture (taken before the blur draws).
c_ob = stripe_contrast(imgs["off-blur"], ix0, iy0, ix1, iy1)
c_lb = stripe_contrast(imgs["liquid-blur"], ix0, iy0, ix1, iy1)
print(f"info stripe contrast off-blur={c_ob:.1f} liquid-blur={c_lb:.1f}")
assert c_ob < 0.6 * c_off, f"KWin's blur didn't blur the test window (contrast {c_ob:.1f}): no check"
assert c_lb > 0.8 * c_lq, f"liquid glass read the blur: contrast {c_lb:.1f} vs {c_lq:.1f} without it"
print("ok   liquid glass reads what lies behind, not KWin's blur under the window")
PY

echo "logs and shots: $N/out"
exit $fail
