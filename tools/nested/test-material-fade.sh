#!/bin/bash
# The window material fades to a new wallpaper (pkg/atom-glass, material.cpp): two nested outputs of different
# sizes (4K, and 4K at scale 2), each with a translucent window wearing Clear (the sharp wallpaper). The pictures
# switch from violet (a) to teal (b), and halfway through that fade to amber (c); later back to violet, with the
# effect unloaded mid-fade. A small probe window animates and logs when each of its frames comes back.
#
#   tools/nested/test-material-fade.sh [atom_glass.so]
#
# Builds nothing: takes atom_glass.so from pkg/atom-glass/build unless given one (build with
# ATOM_PLUGIN_DEST=<scratch> pkg/atom-glass/build.sh). The contract asks for a 4 s fade (Plasma's is 1 s at
# normal speed): a screenshot of both screens takes about a second, and they must land inside it.
# Checks: the fades start once the new pictures are up and repaint every frame while they run (KWin's log), no
# frame comes late, the windows show a mix of the two pictures mid-fade, the change mid-fade starts from what's on
# screen (the shots just before and after it match), the end shows the last picture with the layers under it gone,
# and KWin lives through the unload. Shots in $N/out: a, mid, post (just after c came), c, t (.png). Exit 0 = all good.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)

so="$repo/pkg/atom-glass/build/atom_glass.so"
[ $# -ge 1 ] && so=$(realpath "$1")
[ -f "$so" ] || { echo "no $so: build pkg/atom-glass first" >&2; exit 2; }

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

mkdir -p "$t/plugins/kwin/effects/plugins"
ln -s "$so" "$t/plugins/kwin/effects/plugins/atom_glass.so"
export ATOM_NESTED_PLUGINS="$t/plugins"
export ATOM_NESTED_W=3840 ATOM_NESTED_H=2160 ATOM_NESTED_OUTPUTS=2
export ATOM_WINDOW_MATERIALS="$t/window-materials.json"
export QT_LOGGING_RULES="atom.glass.debug=true"
# KWin's animation speed at 1 (a distro's default may be faster: CachyOS ships 0.25), so the fade is 4 s
mkdir -p "$t/xdg"
printf '[KDE]\nAnimationDurationFactor=1\n' > "$t/xdg/kdeglobals"
export XDG_CONFIG_DIRS="$t/xdg${XDG_CONFIG_DIRS:+:$XDG_CONFIG_DIRS}"

# Each screen's pictures at its own size (as ~/.cache/rice/wall-fit makes them): violet, teal, amber, with grain
# (decode time follows the detail).
python3 - "$t" <<'PY'
import random, sys
from PIL import Image, ImageFilter

out = sys.argv[1]
def make(path, size, tint, seed):
    rnd = random.Random(seed)
    small = Image.new("RGB", (48, 27))
    small.putdata([tuple(max(0, min(255, c + rnd.randint(-25, 25))) for c in tint) for _ in range(48 * 27)])
    img = small.resize(size, Image.BICUBIC)
    img = Image.blend(img, Image.effect_noise(size, 28).convert("RGB"), 0.08).filter(ImageFilter.SHARPEN)
    img.save(path, "JPEG", quality=92)

for i, (name, tint) in enumerate((("a", (150, 60, 190)), ("b", (40, 170, 160)), ("c", (205, 150, 40)))):
    make(f"{out}/{name}0.jpg", (3840, 2160), tint, i)
    make(f"{out}/{name}1.jpg", (1920, 1080), tint, i + 10)
PY

cat > "$t/front.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true
    width: Qt.application.arguments[Qt.application.arguments.length - 2] * 1
    height: Qt.application.arguments[Qt.application.arguments.length - 1] * 1
    flags: Qt.FramelessWindowHint
    title: "material-front"
    color: "#30202030"
}
Q

# Logs the wall-clock time of every frame it gets back (it animates, so it asks for one each refresh).
cat > "$t/probe.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    id: win
    visible: true
    width: 320
    height: 200
    flags: Qt.FramelessWindowHint
    title: "frame-probe"
    color: "black"
    property real last: 0
    Rectangle {
        width: 40; height: 40; color: "white"
        NumberAnimation on x { from: 0; to: 280; duration: 1000; loops: Animation.Infinite }
    }
    onFrameSwapped: {
        const now = Date.now()
        if (win.last > 0)
            console.log("FRAME " + now + " " + (now - win.last))
        win.last = now
    }
}
Q

# A material somebody adds (it reads atomWallpaper(m.uv)), compiled for KWin to test wallpaper crossfading
mkdir -p "$t/wallmat"
echo '{"format": 1, "id": "wallmat", "name": "WallFade", "version": "1", "atom": "2.0", "brings": [{"kind": "material", "ground": "wallpaper", "inputs": ["wallpaper"]}]}' > "$t/wallmat/addon.json"
cat > "$t/wallmat/material.glsl" <<'G'
vec4 atomMaterial(AtomMaterial m) { return vec4(atomWallpaper(m.uv), 1.0); }
G
REPO="$repo" python3 - "$t" <<'PY'
import os, sys
from pathlib import Path
sys.path.insert(0, os.environ["REPO"])
from atom import material_kit as kit
from atom.addons.format import read
t = Path(sys.argv[1])
m = read(t / "wallmat", plain=True).things[0]
(t / "wallmat.kwin.frag").write_text(kit.kwin(kit.shader(m)))
PY

cat > "$t/contract.py" <<'PY'
import json, os, sys
out, dir, pic, outs = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4:]
c = {"format": 1, "radius": 14, "exclude": [], "fade": {"ms": 4000, "curve": "Linear"}, "outputs": {
    name: {"material": "wallmat", "mode": -1, "shader": f"{dir}/wallmat.kwin.frag",
           "light": False, "opaque": True, "veil": 0.0, "grain": 0.0,
           "wallpaper": f"{dir}/{pic}{i}.jpg",
           "surface_lowest": "#101824", "surface_high": "#2a3448",
           "primary": "#c6aefd", "secondary": "#9aa5ce", "tertiary": "#e79182"}
    for i, name in enumerate(outs)}}
tmp = out + ".tmp"
open(tmp, "w").write(json.dumps(c, indent=2) + "\n")
os.replace(tmp, out)
PY

cat > "$t/inner.sh" <<I
#!/bin/bash
set -u
source "\$ATOM_NESTED/env.sh"
OUTS=\$(kscreen-doctor -o 2>/dev/null | sed -E 's/\x1b\[[0-9;]*m//g' | awk '/Output:/ {print \$3}' | sort | head -2 | tr '\n' ' ')
[ -n "\$OUTS" ] || OUTS="Virtual-0 Virtual-1"
set -- \$OUTS
kscreen-doctor "output.\$2.scale.2" >/dev/null 2>&1; sleep 1
kscreen-doctor -o 2>/dev/null | sed -E 's/\x1b\[[0-9;]*m//g' | grep -E 'Output:|Geometry|Scale' >> "\$N/out/probe.log"
echo "effect loaded: \$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass)" >> "\$N/out/probe.log"
contract() { python3 "$t/contract.py" "\$ATOM_WINDOW_MATERIALS" "$t" "\$1" \$OUTS; }

contract a
# a window on each screen (KWin places a new window on the pointer's screen), the probe on the first
\$F move 1920 1080 wait 200
qml6 "$t/front.qml" 2400 1500 >> "\$N/out/front.log" 2>&1 & P1=\$!
sleep 1
\$F move 4800 540 wait 200
qml6 "$t/front.qml" 1200 760 >> "\$N/out/front.log" 2>&1 & P2=\$!
sleep 1
\$F move 1920 1080 wait 200
qml6 "$t/probe.qml" >> "\$N/out/frames.log" 2>&1 & P3=\$!
sleep 3
shot a

echo "SWITCH \$(date +%s%3N) b" >> "\$N/out/switches.log"
contract b
sleep 0.6
shot mid
echo "SWITCH \$(date +%s%3N) c" >> "\$N/out/switches.log"
contract c
sleep 0.05
shot post
sleep 6
shot c
echo "CALM \$(date +%s%3N)" >> "\$N/out/switches.log"

# back to a, and the effect unloads mid-fade, then comes back (it shows a at once: nothing to fade from)
contract a
sleep 1.2
echo "TEARDOWN \$(date +%s%3N)" >> "\$N/out/switches.log"
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect atom_glass >/dev/null 2>&1
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect atom_glass >/dev/null 2>&1
sleep 2
echo "alive: \$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass)" >> "\$N/out/probe.log"
shot t

kill "\$P1" "\$P2" "\$P3" 2>/dev/null || true
wait "\$P1" "\$P2" "\$P3" 2>/dev/null || true
I
chmod +x "$t/inner.sh"

N=$("$here/run.sh" "$t/inner.sh" 80 | tail -1)
fail=0
grep -q 'effect loaded: true' "$N/out/probe.log" && echo "ok   KWin loaded atom_glass" || { echo "FAIL KWin didn't load atom_glass"; fail=1; }

python3 - "$N/out" <<'PY' || fail=1
import re, statistics, sys
from pathlib import Path
from PIL import Image

out = Path(sys.argv[1])
kwin = (out / "kwin.log").read_text()
probe = (out / "probe.log").read_text()
ok = True
def say(good, msg):
    global ok
    print(("ok   " if good else "FAIL ") + msg)
    ok &= bool(good)

for line in kwin.splitlines():
    if "atom.glass" in line and re.search(r"fade|picture|unloading", line):
        print("log  " + line.split("atom.glass")[-1].strip(": "))

# the fades, from KWin's log: b over a on each screen, c over a and the halted b, then back to a (the unload)
starts = re.findall(r"material fade on (\S+): a material over (\d) layer\(s\), (\d+) ms, (\w+)", kwin)
dones = re.findall(r"material fade on (\S+) done: (\d+) ms, (\d+) frames, (\d) layer\(s\) dropped", kwin)
outs = sorted({s[0] for s in starts})
say(len(outs) == 2, f"fades on both screens ({outs})")
for o in outs:
    # (the first: a fades in from nothing, the contract being new to the effect)
    mine = [s for s in starts if s[0] == o]
    under = [s[1] for s in mine]
    say(under[:4] == ["0", "1", "2", "1"], f"{o}: a from nothing, b over a, c over a and the halted b, a over c ({under})")
    say(all(s[2] == "4000" and s[3] == "Linear" for s in mine), f"{o}: as long and along the curve the contract says")
    d = [x for x in dones if x[0] == o and x[3] == "2"]
    say(len(d) == 1, f"{o}: when c is all there, the 2 layers under it go ({d})")
    if d:
        ms, frames = int(d[0][1]), int(d[0][2])
        # every frame repainted while it fades (the virtual outputs run at 60 Hz)
        say(frames >= 0.6 * ms * 60 / 1000, f"{o}: repainted each frame while fading ({frames} frames in {ms} ms)")

# no frame late while anything fades or switches
frames = [(int(m[1]), int(m[2])) for m in re.finditer(r"FRAME (\d+) (\d+)", (out / "frames.log").read_text())]
marks = [l.split() for l in (out / "switches.log").read_text().splitlines()]
t0 = next(int(m[1]) for m in marks if m[0] == "SWITCH")
t1 = next(int(m[1]) for m in marks if m[0] == "CALM")
during = [d for t, d in frames if t0 < t <= t1]
print(f"info frames while fading: {len(during)}, median {statistics.median(during) if during else 0} ms, longest {max(during, default=0)} ms")
say(during and max(during) <= 4 * 1000 / 60 + 3, "no frame held while the materials fade")

# The windows' colours. The shots hold both screens side by side, logically 3840 + 1920 wide and 2160 high (the
# first 4K at scale 1, the second 4K at scale 2); each window sits in the middle of its screen (2400 x 1500 and
# 1200 x 760), the probe in the middle of the first: sample each window's left part.
def region(img, which):
    w, h = img.size
    x0, x1, y0, y1 = (900, 1500, 600, 1600) if which == 0 else (3840 + 420, 3840 + 900, 260, 820)
    box = (round(x0 * w / 5760), round(y0 * h / 2160), round(x1 * w / 5760), round(y1 * h / 2160))
    px = img.convert("RGB").crop(box).resize((24, 24)).load()
    cs = [px[x, y] for x in range(24) for y in range(24)]
    return tuple(sum(c[i] for c in cs) / len(cs) for i in range(3))

# each picture as the window shows it: the picture (its tint with a little grain) under the window's own tint
def seen(tint):
    return tuple(0.812 * (0.92 * c + 0.08 * 128) + 6 for c in tint)
A, B, C = seen((150, 60, 190)), seen((40, 170, 160)), seen((205, 150, 40))
def along(c, p, q):
    """how far c lies from p toward q (0..1), by least squares"""
    d = [q[i] - p[i] for i in range(3)]
    return sum((c[i] - p[i]) * d[i] for i in range(3)) / sum(x * x for x in d)
shots = {n: Image.open(out / f"{n}.png") for n in ("a", "mid", "post", "c", "t")}
halts = dict(re.findall(r"material fade on (\S+) halted at ([\d.]+)", kwin))
print(f"info shot size {shots['a'].size}")
for s in (0, 1):
    col = {n: region(im, s) for n, im in shots.items()}
    print(f"info screen {s}: " + ", ".join(f"{n}={tuple(round(v) for v in c)}" for n, c in col.items()))
    say(along(col["a"], A, B) < 0.15, f"screen {s}: starts on a")
    m = along(col["mid"], A, B)
    say(0.05 < m < 0.9, f"screen {s}: mid-fade shows both pictures ({m:.2f} of the way to b)")
    # c came over b mid-fade: b halted where it was, and c (its picture loading, then barely begun) changes little
    halt = float(halts.get(outs[s] if len(outs) > s else "", -1))
    post = along(col["post"], A, B)
    say(0.1 < halt < 0.9 and m - 0.05 <= post and abs(post - halt) < 0.15,
        f"screen {s}: the change mid-fade starts from what's on screen (b halted at {halt:.2f}, shown {post:.2f})")
    say(along(col["c"], B, C) > 0.85 and along(col["c"], A, C) > 0.85, f"screen {s}: ends on c")
    say(along(col["t"], C, A) > 0.85, f"screen {s}: after the unload mid-fade, a at once")

crash = re.search(r"Segmentation|SIGSEGV|SIGABRT|Aborted|KCrash|ASSERT|use-after|double free", kwin)
say(not crash and "alive: true" in probe, f"KWin lived through the unload mid-fade ({crash[0] if crash else 'alive'})")
sys.exit(0 if ok else 1)
PY

echo "logs and shots: $N/out"
exit $fail
