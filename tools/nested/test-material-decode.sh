#!/bin/bash
# The window material's picture never holds up KWin's paint (pkg/atom-glass, material.cpp): on a 4K nested
# output, the screen-sized wallpaper (as ~/.cache/rice/wall-fit makes it) of a material that shows it (one someone
# adds: none of the built-in ones reads a picture) switches back and forth under a translucent window, while a small probe window animates and logs when each of its frames comes
# back. A picture decoded inside the paint shows as one long frame right after each switch.
#
#   tools/nested/test-material-decode.sh [atom_glass.so] [--bench]
#
# Builds nothing: takes atom_glass.so from pkg/atom-glass/build unless given one (build with
# ATOM_PLUGIN_DEST=<scratch> pkg/atom-glass/build.sh, or cmake into a scratch build dir).
# --bench: only measure and print (no pass/fail), e.g. for an older build.
# Prints each switch's longest frame, the longest frame elsewhere, and the effect's decode/upload timings;
# shots in $N/out: a.png, b.png (the window over each picture once it has switched), t.png (after the teardown
# phase: the effect unloaded and loaded again while pictures decode and go up). Exit 0 = all good.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)

so="$repo/pkg/atom-glass/build/atom_glass.so"
bench=0
for a in "$@"; do
    case "$a" in
        --bench) bench=1 ;;
        *) so=$(realpath "$a") ;;
    esac
done
[ -f "$so" ] || { echo "no $so: build pkg/atom-glass first" >&2; exit 2; }

t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

mkdir -p "$t/plugins/kwin/effects/plugins"
ln -s "$so" "$t/plugins/kwin/effects/plugins/atom_glass.so"
export ATOM_NESTED_PLUGINS="$t/plugins"
export ATOM_NESTED_W=3840 ATOM_NESTED_H=2160
export ATOM_WINDOW_MATERIALS="$t/window-materials.json"
export QT_LOGGING_RULES="atom.glass.debug=true"

# Two 4K wallpapers with a photo's detail (smooth shapes + grain: JPEG decode time follows the detail), one
# violet and one teal, saved as wall_fit saves them (quality 92).
python3 - "$t/a.jpg" "$t/b.jpg" <<'PY'
import random, sys
from PIL import Image, ImageFilter

W, H = 3840, 2160
def make(path, tint, seed):
    rnd = random.Random(seed)
    small = Image.new("RGB", (96, 54))
    small.putdata([tuple(max(0, min(255, c + rnd.randint(-70, 70))) for c in tint) for _ in range(96 * 54)])
    img = small.resize((W, H), Image.BICUBIC)
    grain = Image.effect_noise((W, H), 28).convert("RGB")
    img = Image.blend(img, grain, 0.18).filter(ImageFilter.SHARPEN)
    img.save(path, "JPEG", quality=92)

make(sys.argv[1], (150, 60, 190), 1)    # violet
make(sys.argv[2], (40, 170, 160), 2)    # teal
PY

# The material: the sharp wallpaper, built for KWin as `atom addon add` builds it.
mkdir "$t/wall"
echo '{"format": 1, "id": "wall", "name": "Wall", "version": "1", "atom": "2.0", "brings": [{"kind": "material", "ground": "wallpaper", "inputs": ["wallpaper"]}]}' > "$t/wall/addon.json"
echo 'vec4 atomMaterial(AtomMaterial m) { return vec4(atomWallpaper(m.uv), 1.0); }' > "$t/wall/material.glsl"
PYTHONPATH="$repo" python3 - "$t" <<'PY'
import sys
from pathlib import Path
from atom import material_kit as kit
from atom.addons.format import read
t = Path(sys.argv[1])
m = read(t / "wall", plain=True).things[0]
(t / "wall.kwin.frag").write_text(kit.kwin(kit.shader(m)))
PY

cat > "$t/front.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true
    width: 2000
    height: 1400
    flags: Qt.FramelessWindowHint
    title: "material-front"
    color: "#40202030"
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

cat > "$t/contract.py" <<'PY'
import json, os, sys
out, connector, picture = sys.argv[1:4]
c = {"format": 1, "radius": 14, "exclude": [], "outputs": {connector: {
    "material": "wall", "shader": os.path.join(os.path.dirname(out), "wall.kwin.frag"), "mode": -1, "opaque": True,
    "light": False, "veil": 0.2, "grain": 0.0, "wallpaper": picture,
    "surface_lowest": "#101824", "surface_high": "#2a3448",
    "primary": "#c6aefd", "secondary": "#9aa5ce", "tertiary": "#e79182"}}}
tmp = out + ".tmp"
open(tmp, "w").write(json.dumps(c, indent=2) + "\n")
os.replace(tmp, out)
PY

cat > "$t/inner.sh" <<I
#!/bin/bash
set -u
source "\$ATOM_NESTED/env.sh"
OUT_NAME=\$(kscreen-doctor -o 2>/dev/null | sed -E 's/\x1b\[[0-9;]*m//g' | awk '/Output:/ {print \$3; exit}')
[ -n "\$OUT_NAME" ] || OUT_NAME="Virtual-0"
echo "effect loaded: \$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass)" >> "\$N/out/probe.log"

python3 "$t/contract.py" "\$ATOM_WINDOW_MATERIALS" "\$OUT_NAME" "$t/a.jpg"
qml6 "$t/front.qml" >> "\$N/out/front.log" 2>&1 &
FRONT_PID=\$!
sleep 1
qml6 "$t/probe.qml" >> "\$N/out/frames.log" 2>&1 &
PROBE_PID=\$!
sleep 2.5

for i in 1 2 3 4 5 6 7 8; do
    if [ \$((i % 2)) = 1 ]; then pic=b; else pic=a; fi
    echo "SWITCH \$(date +%s%3N) \$pic" >> "\$N/out/switches.log"
    python3 "$t/contract.py" "\$ATOM_WINDOW_MATERIALS" "\$OUT_NAME" "$t/\$pic.jpg"
    sleep 1.3
    [ \$i = 7 ] && shot b
    [ \$i = 8 ] && shot a
done

# Teardown: the effect unloads while its picture decodes, while it goes up, once it's up, and while a decode
# it dropped (the picture switched away mid-decode) still runs. KWin must live through all of it.
echo "TEARDOWN \$(date +%s%3N)" >> "\$N/out/teardown.log"
fx() { qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.\$1 atom_glass >/dev/null 2>&1; }
for d in 0.02 0.04 0.06 0.08 0.10 0.12 0.16 0.30; do
    fx unloadEffect; fx loadEffect; sleep \$d
done
for d in 0.03 0.05; do
    fx unloadEffect; fx loadEffect; sleep 0.4
    python3 "$t/contract.py" "\$ATOM_WINDOW_MATERIALS" "\$OUT_NAME" "$t/b.jpg"; sleep 0.06
    python3 "$t/contract.py" "\$ATOM_WINDOW_MATERIALS" "\$OUT_NAME" "$t/a.jpg"; sleep 0.03
    python3 "$t/contract.py" "\$ATOM_WINDOW_MATERIALS" "\$OUT_NAME" "$t/b.jpg"; sleep \$d
done
fx unloadEffect; fx loadEffect; sleep 1.2
echo "alive: \$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass)" >> "\$N/out/teardown.log"
shot t

kill "\$PROBE_PID" "\$FRONT_PID" 2>/dev/null || true
wait "\$PROBE_PID" "\$FRONT_PID" 2>/dev/null || true
I
chmod +x "$t/inner.sh"

N=$("$here/run.sh" "$t/inner.sh" 60 | tail -1)
fail=0
grep -q 'effect loaded: true' "$N/out/probe.log" && echo "ok   KWin loaded atom_glass" || { echo "FAIL KWin didn't load atom_glass"; fail=1; }

python3 - "$N/out" "$bench" <<'PY' || fail=1
import re, statistics, sys
from pathlib import Path
from PIL import Image

out, bench = Path(sys.argv[1]), sys.argv[2] == "1"
frames = [(int(m[1]), int(m[2])) for m in re.finditer(r"FRAME (\d+) (\d+)", (out / "frames.log").read_text())]
switches = [int(l.split()[1]) for l in (out / "switches.log").read_text().splitlines()]
assert frames and switches, "no frames or switches logged"
# the contract is read again 20 ms after it changes; give the picture a second to load and show
win = 1000
per = []
for s in switches:
    ds = [d for t, d in frames if s < t <= s + win]
    per.append(max(ds) if ds else 0)
teardown = (out / "teardown.log").read_text() if (out / "teardown.log").exists() else ""
td = re.search(r"TEARDOWN (\d+)", teardown)
td_start = int(td[1]) if td else float("inf")
calm = [d for t, d in frames
        if switches[0] - 1500 < t < td_start and not any(s < t <= s + win for s in switches)]
med = statistics.median(d for _, d in frames)
print(f"info frames {len(frames)}, median {med} ms; longest frame after each switch: {per} ms")
print(f"info longest frame away from switches: {max(calm) if calm else 0} ms")
for line in (out / "kwin.log").read_text().splitlines():
    if "atom.glass" in line and re.search(r"picture|PROBE", line):
        print("log  " + line.split("atom.glass")[-1].strip(": "))

ok = True
if not bench:
    # 4 refreshes at 60 Hz: room for a busy machine, far under a 4K decode inside the paint (~50+ ms)
    worst = max(per)
    if worst > 4 * 1000 / 60 + 3:
        print(f"FAIL a switch held a frame for {worst} ms"); ok = False
    else:
        print(f"ok   no switch held a frame (longest {worst} ms)")

    # the window shows each picture once it has switched (violet a, teal b), never nothing
    def mean(img):    # the window's left part (KWin centres both windows; the probe sits in the middle)
        px = img.convert("RGB").resize((96, 54)).load()
        cs = [px[x, y] for x in range(25, 42) for y in range(12, 42)]
        return tuple(sum(c[i] for c in cs) / len(cs) for i in range(3))
    ma, mb = mean(Image.open(out / "a.png")), mean(Image.open(out / "b.png"))
    print(f"info mean under the window: a={tuple(round(v) for v in ma)} b={tuple(round(v) for v in mb)}")
    if ma[2] > ma[1] + 20 and mb[1] > mb[0] + 40:
        print("ok   the window shows the new picture after each switch")
    else:
        print("FAIL the window doesn't show the picture it was switched to"); ok = False

    # teardown: KWin lived through every unload, some of them came mid-decode and mid-upload, and the effect
    # loaded again afterwards and drew the last picture (teal b)
    kwin = (out / "kwin.log").read_text()
    unloads = [tuple(map(float, u)) for u in
               re.findall(r"unloading with (\d+) picture\(s\) decoding and (\d+) going up; waited ([\d.]+) ms", kwin)]
    dec, up = sum(1 for u in unloads if u[0]), sum(1 for u in unloads if u[1])
    print(f"info unloads mid-decode: {dec}, mid-upload: {up}, longest wait {max((u[2] for u in unloads), default=0)} ms")
    crash = re.search(r"Segmentation|SIGSEGV|SIGABRT|Aborted|KCrash|QThread: Destroyed|ASSERT|use-after|double free",
                      kwin)
    mt = mean(Image.open(out / "t.png"))
    if crash or "alive: true" not in teardown:
        print(f"FAIL KWin didn't live through the unloads ({crash[0] if crash else 'no answer'})"); ok = False
    elif not dec or not up:
        print("FAIL no unload came while a picture was decoding or going up (timings off?)"); ok = False
    elif not mt[1] > mt[0] + 40:
        print(f"FAIL after the unloads the window doesn't show the picture (mean {tuple(round(v) for v in mt)})"); ok = False
    else:
        print("ok   KWin lived through unloads mid-decode and mid-upload, and the effect came back")
sys.exit(0 if ok else 1)
PY

echo "logs and shots: $N/out"
exit $fail
