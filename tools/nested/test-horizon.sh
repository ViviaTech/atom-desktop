#!/bin/bash
# The voice agent's light in the top strip (modules/voice/qml/AtomVoice/Horizon.qml, laid over Glimpse's band through
# the palette's `_top.overlays`), nested at the main screen's logical size in its real palette: a fake agent state
# file (under Shell.debug the light reads $XDG_CACHE_HOME/atom-voice-test/state.json, never the live agent's) walks
# idle -> listening (the wake's sparks, then the user's voice as `level`) -> thinking -> speaking (a made-up
# loudness envelope) -> a follow-up (`waiting`: the fuse) -> idle. Screenshots in $N/out: idle, wake, listening, talk,
# thinking, speak-1..3, fuse-1, fuse-2, ended. Exit 0 = all good.
#   tools/nested/test-horizon.sh [OUT_DIR]      (copies the shots there too)
set -u
export ATOM_NESTED_LOCK=1       # (settings and state as a layer of the session's own: nothing real is written)
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
copy_to=${1:-}
state="$HOME/.local/state/rice"
main=$("$here/main-palette.sh") || exit 2
[ -e "$state/palette-Virtual-0.json" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
strip=$(python3 - "$repo" "$state" "$main" <<'PY'
import json, sys
sys.path.insert(0, sys.argv[1])
from atom import modules, panel
p = json.load(open(sys.argv[3]))
p.setdefault("_floor", panel.floor(p))
p["_top"] = {"overlays": modules.top_overlays()}
open(f"{sys.argv[2]}/palette-Virtual-0.json", "w").write(json.dumps(p, indent=2) + "\n")
g = json.load(open(f"{sys.argv[2]}/glimpse.json"))
print(round(g.get("stripHeight", 8) * p.get("_topScale", 1)))
PY
)
trap 'rm -f "$state/palette-Virtual-0.json"' EXIT

wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
t=$(mktemp -d)
source "$here/bar-applets.sh"
bar_applets 0 1 30 "$wall" "preferred://filemanager,applications:org.kde.konsole.desktop" > "$t/appletsrc"
# (the test island turns Shell.debug on: the light then reads the test's state file)
printf '[Containments][1][Applets][99]\nimmutability=1\nplugin=com.atom.test.islanda\n\n' >> "$t/appletsrc"
sed -i '0,/^\[Containments\]\[1\]\[General\]/{n;s/^AppletOrder=\(.*\)/AppletOrder=\1;99/}' "$t/appletsrc"

cat > "$t/fs-app.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true
    visibility: Window.FullScreen
    color: "#c8d4e0"
    title: "fullscreen bright canvas"
}
Q

cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=52\n\n' > "$N/config/plasmashellrc"
mkdir -p "$N/cache/atom-voice-test"
python3 - "$HOME/.config/atom-plasma/settings.json" <<'PY'      # (the module on: this session's own layer over the settings, below)
import json, sys
s = json.load(open(sys.argv[1])); s.setdefault("modules", {}).setdefault("voice", {}).update(mode="on", enabled=True)
open(sys.argv[1], "w").write(json.dumps(s))
PY
say() {     # the agent's state file, as it writes it (temp file, then renamed): say STATE [level|follow-seconds]
    python3 - "$N/cache/atom-voice-test/state.json" "$@" <<'PY'
import json, math, os, sys, time
path, state = sys.argv[1], sys.argv[2]
arg = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
now = time.time()
doc = {"state": state, "muted": False, "models": "loaded", "jobs": [], "ts": now, "level": 0.0, "waiting": None}
if state == "speaking":         # ~4 s of made-up syllables, 20 a second
    env = [round(abs(math.sin(i * 0.9)) ** 0.6 * (0.55 + 0.45 * math.sin(i * 0.23) ** 2), 2) for i in range(80)]
    doc["speech"] = {"t0": round(now, 3), "hz": 20, "env": env}
elif state == "listening" and len(sys.argv) > 4:     # a follow-up: waiting `arg` seconds for a first word
    doc["waiting"] = {"since": round(now, 2), "until": round(now + arg, 2), "follow": True}
elif state == "listening":
    doc["level"] = arg
open(path + ".tmp", "w").write(json.dumps(doc))
os.replace(path + ".tmp", path)
PY
}
talk() {    # the user's voice: the agent's 80 ms frames, as levels in tenths
    for l in 0.3 0.6 0.8 0.7 0.4 0.2 0.5 0.9 0.8 0.6 0.3 0.1 0.4 0.7 0.9 0.6; do say listening $l; sleep 0.08; done
}
say idle
start_plasma 12
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "desktops().forEach(d => { d.currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General']; d.writeConfig('Image', 'file://$WALL') })" >/dev/null
python3 "$REPO/tools/nested/atom_bars.py" "$REPO" "$N" >> "$N/out/app.log" 2>&1; sleep 3
$F move 800 400 wait 300 move 810 410 wait 1500
mark "idle"; shot idle
say listening; sleep 0.3; shot wake; sleep 1.3; mark "listening"; shot listening
talk & tp=$!; sleep 0.75; shot talk; wait $tp
sleep 0.4; say thinking; sleep 1.4; mark "thinking"; shot thinking
say working; sleep 1.0; mark "working"; shot working
say speaking; sleep 0.9; shot speak-1; sleep 0.55; shot speak-2; sleep 0.7; shot speak-3; mark "spoke"
say listening 4 follow; sleep 0.8; shot fuse-1; sleep 2.2; shot fuse-2; mark "follow-up"
say warm; sleep 1.0; mark "warm"; shot warm
say idle; sleep 2.6; mark "ended"; shot ended
# Fullscreen test: bright fullscreen app hides the black bezel strip, yet Horizon still renders on top
qml6 "$FS_APP" >> "$N/out/app.log" 2>&1 & fs_pid=$!
sleep 2.0
mark "fs-idle"; shot fs-idle
say speaking; sleep 1.5; mark "fs-speaking"; shot fs-speaking
say idle; sleep 2.4; mark "fs-ended"; shot fs-ended
kill $fs_pid 2>/dev/null || true
sleep 1
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(WALL="$wall" FS_APP="$t/fs-app.qml" ATOM_NESTED_W=2227 ATOM_NESTED_H=1253 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 150 | tail -1)
L="$N/out/plasmashell.log"
fail=0
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "the strip loaded the light" 'ATOM horizon Virtual-0 phase idle' "$L"
check "it heard 'listening'" 'ATOM horizon Virtual-0 phase listening' "$L"
check "it heard 'thinking'" 'ATOM horizon Virtual-0 phase thinking' "$L"
check "it heard 'working'" 'ATOM horizon Virtual-0 phase working' "$L"
check "it heard 'speaking'" 'ATOM horizon Virtual-0 phase speaking' "$L"
check "it heard 'warm'" 'ATOM horizon Virtual-0 phase warm' "$L"
check "it lit" 'ATOM horizon Virtual-0 lit true' "$L"
check "it went out when the talk ended" 'ATOM horizon Virtual-0 lit false' "$L"
grep -E "ATOM horizon|horizon|Horizon" "$L" | grep -vE "ATOM ##" | head -30
# the strip's middle: lit while it listens, thinks, works, speaks and stays warm; nothing under the strip on desktop;
# dark again after; and in fullscreen: no upper black line while Horizon still renders clearly on top.
python3 - "$N/out" "$strip" <<'PY' || fail=1
import sys
from PIL import Image, ImageChops, ImageStat
out, strip = sys.argv[1], int(sys.argv[2])
W = 2227
inside = (W // 2 - 260, 0, W // 2 + 260, strip)
below = (W // 2 - 260, strip + 2, W // 2 + 260, strip + 24)
def diff(name, box, base="idle"):
    a = Image.open(f"{out}/{name}.png").convert("RGB").crop(box)
    b = Image.open(f"{out}/{base}.png").convert("RGB").crop(box)
    return sum(ImageStat.Stat(ImageChops.difference(a, b)).mean) / 3
def mean_rgb(name, box):
    return ImageStat.Stat(Image.open(f"{out}/{name}.png").convert("RGB").crop(box)).mean
names = ("wake", "listening", "talk", "thinking", "working", "speak-1", "speak-2", "speak-3", "fuse-1", "fuse-2", "warm", "ended")
v = {n: diff(n, inside) for n in names}
u = {n: diff(n, below) for n in names}
print("strip %d px; light in the strip's middle (change from idle):" % strip, {k: round(x, 1) for k, x in v.items()})
print("under the strip:", {k: round(x, 2) for k, x in u.items()})
fs_center = diff("fs-speaking", (W // 2 - 260, 0, W // 2 + 260, strip + 10), base="fs-idle")
fs_edge_idle = mean_rgb("fs-idle", (40, 0, 220, strip))
fs_edge_active = mean_rgb("fs-speaking", (40, 0, 220, strip))
fs_end = diff("fs-ended", (W // 2 - 260, 0, W // 2 + 260, strip + 10), base="fs-idle")
print("fullscreen: center diff=%.1f, end diff=%.2f, edge idle=%s, edge active=%s" % (
    fs_center, fs_end, [round(x) for x in fs_edge_idle], [round(x) for x in fs_edge_active]))
bad = []
if not v["listening"] > 12: bad.append("listening isn't bright enough")
if not v["thinking"] > 8: bad.append("thinking isn't bright enough")
if not v["working"] > 6: bad.append("working isn't lit")
if not max(v["speak-1"], v["speak-2"], v["speak-3"]) > 12: bad.append("speaking isn't bright enough")
if not v["fuse-2"] < v["fuse-1"]: bad.append("the follow-up's fuse didn't burn down")
if not v["warm"] > 2.5: bad.append("warm ready ember isn't visible")
if not v["ended"] < 0.5: bad.append("it didn't go dark again")
if max(u.values()) > 1.0: bad.append("light spilled under the strip")
if not fs_center > 8: bad.append("horizon did not appear on top of fullscreen app")
if min(fs_edge_idle) < 160 or min(fs_edge_active) < 160: bad.append("upper black bar appeared in fullscreen")
if not fs_end < 0.5: bad.append("fullscreen horizon did not go clear after ending")
for b in bad: print("FAIL", b)
sys.exit(1 if bad else 0)
PY
[ -n "$copy_to" ] && { mkdir -p "$copy_to"; cp "$N"/out/*.png "$copy_to"/; }
echo "shots in $N/out"
exit $fail
