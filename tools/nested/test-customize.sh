#!/bin/bash
# The Customize page (qml/Atom/customize/), for real: a nested Plasma whose whole home is a throwaway one. It opens over the desktop at the
# place asked for; a style picked with the keys is worn and Ctrl+Z takes it back; what's typed is found and Enter puts it on the desktop;
# Esc leaves the desktop as it was, and the page opens again, as often as it's asked for.
#   tools/nested/test-customize.sh [OUT_DIR]        (copies the log and the shots there)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
export ATOM_NESTED_LOCK=1        # (nothing real is written, and no system bus)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
python3 - "$t" <<'PY'
import sys
from pathlib import Path
from PIL import Image, ImageDraw
t = Path(sys.argv[1])
(t / "walls").mkdir()
im = Image.new("RGB", (1600, 900), (24, 34, 70))
ImageDraw.Draw(im).polygon([(0, 900), (0, 800), (900, 760), (1600, 840), (1600, 900)], fill=(14, 18, 34))
im.save(t / "walls/night.png")
layout = '{"version":1,"zones":{"start":[{"id":"go","items":[2],"props":{"role":"jewel"}}],"center":[],"end":[{"id":"time","items":[3],"props":{}}]},"stash":[]}'
(t / "appletsrc").write_text(f"""[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=com.viviatech.bar
wallpaperplugin=org.kde.image

[Containments][1][Applets][2]
immutability=1
plugin=com.viviatech.launcher

[Containments][1][Applets][3]
immutability=1
plugin=com.viviatech.clock

[Containments][1][General]
AppletOrder=2;3
Layout={layout}
Style=islands

[Containments][40]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
""")
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/deck.sh"
deck_home
start_plasma 9
R "$HOME/Pictures/Wallpapers/night.png" --screen all
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "desktops().forEach(d => { const g = screenGeometry(d.screen); if (!d.widgets('com.viviatech.desk').length) d.addWidget('com.viviatech.desk', g.width - 31, g.height - 31, 1, 1) })" >/dev/null
sleep 3
state() {   # whose bar is held (the page's screen while it's open), the taskbar's style, what's on the desktop; and a picture
    settled 0.6
    python3 - "$1" "$(qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Peek cover)" "$(python3 "$REPO/rice.py" bar 2>/dev/null)" >> "$N/out/states" <<'PY'
import json, os, sys
d = json.load(open(os.path.expanduser("~/.local/state/rice/desktop-Virtual-0.json")))
print(json.dumps({"name": sys.argv[1], "pin": json.loads(sys.argv[2] or "{}").get("pin", ""), "bars": sys.argv[3], "desk": [w["id"] for w in d["widgets"]]}))
PY
    shot "$1"
}
$F move 700 300 wait 1200; state desktop
R customize taskbar --screen Virtual-0; sleep 2.6; state open
$F key 106 wait 500 key 106 wait 500 key 28 wait 1800; state bubbles           # (the first key only shows where they start: the styles)
$F keydown 29 wait 60 key 44 wait 60 keyup 29 wait 1800; state undone
$F type weather wait 1200; shot found; $F key 28 wait 2500; state weather
for i in 1 2 3; do $F key 1 wait 900; done; sleep 1.5; state left
for i in 1 2; do
    R customize desktop clock --screen Virtual-0; sleep 2.6; state "again$i"
    for k in 1 2 3; do $F key 1 wait 900; done; sleep 1.5; state "left$i"
done
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(WALLS="$t/walls" ATOM_NESTED_ID=${ATOM_NESTED_ID:-customize} "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 150 | tail -1)
python3 - "$N" <<'PY'
import json, re, sys
from pathlib import Path
import numpy as np
from PIL import Image
N = Path(sys.argv[1]) / "out"
log, said = ((N / f).read_text(errors="replace") for f in ("plasmashell.log", "rice.log"))
S = {s["name"]: s for s in map(json.loads, (N / "states").read_text().splitlines())}
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)[:900]) if info != "" and not ok else ""))
    fail |= not ok
def pic(name): return np.asarray(Image.open(N / f"{name}.png").convert("RGB").resize((800, 450)), int)
def other(a, b, rows=slice(None)):              # the share of the picture that isn't the same
    return float((np.abs(pic(a) - pic(b)).sum(axis=2) > 40)[rows].mean())
style = lambda s: re.findall(r"\b(islands|bubbles|full|drawer)\b(?!:)", S[s]["bars"])[:1]
is_up = lambda s: S[s]["pin"] == "Virtual-0" and other("desktop", s) > 0.3
away = lambda s: S[s]["pin"] == "" and other("desktop", s) < 0.12
check("it opens over the desktop", is_up("open"), (S["open"]["pin"], other("desktop", "open")))
check("a style picked with the keys is worn", (style("open"), style("bubbles")) == (["islands"], ["bubbles"]), (style("open"), style("bubbles")))
check("Ctrl+Z takes it back", style("undone") == ["islands"], style("undone"))
check("typed, found, Enter: it's on the desktop", "weather" in S["weather"]["desk"] and "weather" not in S["undone"]["desk"], (S["undone"]["desk"], S["weather"]["desk"]))
check("Esc leaves, and the desktop is back", away("left"), (S["left"]["pin"], other("desktop", "left")))
check("it opens again, and again", is_up("again1") and is_up("again2"), [(S[s]["pin"], other("desktop", s)) for s in ("again1", "again2")])
check("...and leaves nothing behind", away("left1") and away("left2") and other("left", "left2") < 0.01, [(S[s]["pin"], other("left", s)) for s in ("left1", "left2")])
bad = sorted({x for x in log.splitlines() if re.search(r"(qml/Atom/customize|qml/Atom/look|AtomBar|KdeWidgets).*(Error|Warning|undefined|not a |Unable|loop)|Atom customize:", x)})
check("no errors of the page's in the log", not bad, bad[:5])
wrong = [x for x in said.splitlines() if x.startswith("exit ") and not x.startswith("exit 0")]
check("every command went well", not wrong, wrong)
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp -r "$N/out/." "$copy_to/"
exit $rc
