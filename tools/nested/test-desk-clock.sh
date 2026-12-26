#!/bin/bash
# The desktop's clock and its looks (atom/deskclock.py, com.viviatech.desk), for real: a nested Plasma whose whole home is a
# throwaway one, so `atom desk clock NAME` and the Theme page's cards do what they say. The quiet clock gives way to each face
# and comes back; a face follows a new wallpaper; a right click on its digits opens the desktop's menu (nothing of it is in
# the way); one that doesn't load leaves the quiet clock there; undo; a module's figure on it (Clawd).
#   tools/nested/test-desk-clock.sh [OUT_DIR]        (copies the log and the shots there)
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
(t / "home/Pictures/Wallpapers").mkdir(parents=True)
(t / "home/.config/atom-plasma").mkdir(parents=True)
for n, sky, hill in (("night", (24, 34, 70), (14, 18, 34)), ("day", (226, 232, 238), (120, 150, 110))):
    im = Image.new("RGB", (1600, 900), sky)
    ImageDraw.Draw(im).polygon([(0, 900), (0, 800), (900, 760), (1600, 840), (1600, 900)], fill=hill)
    im.save(t / f"home/Pictures/Wallpapers/{n}.png")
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
REAL=$HOME
cp -r "$T/home" "$N/home"
export HOME=$N/home
mkdir -p "$HOME"/.local/state/rice "$HOME"/.local/lib/qt6 "$HOME"/.cache/rice
ln -sfn "$N/data" "$HOME/.local/share"
ln -sfn "$REPO" "$HOME/.config/plasma-rice"
ln -sfn "$REAL/.local/lib/qt6/qml" "$HOME/.local/lib/qt6/qml"
cat > "$HOME/.config/atom-plasma/settings.json" <<J
{"version": 3, "icons": {"set": "breeze-dark"}, "wallpaper": {"folder": "$HOME/Pictures/Wallpapers"}, "lock": {"face": "plasma"},
 "modules": {"keyboard_lights": {"mode": "off"}, "login_theme": {"mode": "off"}, "boot_theme": {"mode": "off"},
             "claude": {"mode": "on", "config": {"clawd_desk": false}}, "update_check": {"mode": "off"}}}
J
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=49\n' > "$N/config/plasmashellrc"
start_plasma 9
W=$HOME/Pictures/Wallpapers
R() { python3 "$REPO/rice.py" "$@" >> "$N/out/rice.log" 2>&1; echo "exit $? rice.py $*" >> "$N/out/rice.log"; }
at() {      # what's worn and where, by the palette the desk reads
    flock -w 60 "$HOME/.local/state/rice/rice.lock" true
    $F move 1590 300 wait "${2:-3200}"
    python3 - "$1" >> "$N/out/states" <<'PY'
import json, os, sys
h = os.path.expanduser("~/")
p = json.load(open(h + ".local/state/rice/palette-Virtual-0.json"))
print(json.dumps({"name": sys.argv[1], "clock": p.get("_clock"), "layout": p["_layout"], "scale": p["_scale"],
                  "set": (json.load(open(h + ".config/atom-plasma/settings.json")).get("desk") or {}).get("clock")}))
PY
    shot "$1"
}
R "$W/night.png" --screen all
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "desktops().forEach(d => { const g = screenGeometry(d.screen); if (!d.widgets('com.viviatech.desk').length) d.addWidget('com.viviatech.desk', g.width - 31, g.height - 31, 1, 1) }); locked = false" >/dev/null
sleep 3
at quiet
R desk clock monument;       at monument
mark "menu"
X=$(python3 -c "import json, os; c = json.load(open(os.path.expanduser('~/.local/state/rice/palette-Virtual-0.json')))['_clock']['d']['places']['monument']['digits'][1]; print(round(c[0] + c[2] / 2), round(c[1] + c[3] / 2))")
$F move $X click right wait 900; shot menu; $F key 1 wait 400
mark "menu done"
R "$W/day.png" --screen all; at monument-day
R desk clock orbit;          at orbit
R undo;                      at undone
R desk clock still;          at still
R modules set claude clawd_desk true;  at figure
R modules set claude clawd_desk false
python3 "$REPO/rice.py" addon new face test.broken "$HOME/broken" >/dev/null; R addon link "$HOME/broken"
printf 'import QtQuick\nNoSuchThing { }\n' > "$HOME/broken/Face.qml"
R desk clock test.broken;    at broken
R desk clock quiet;          at quiet-again
R desk clock monolith
qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post themeOpen "{\"tab\":\"desk\",\"at\":$(date +%s)}" >/dev/null
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu
$F wait 4500; shot page
$F key 106 wait 500; shot page-next; $F key 28 wait 3000; shot page-chosen; $F key 1 wait 500 key 1 wait 1500
at page-worn
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(T="$t" ATOM_NESTED_ID=${ATOM_NESTED_ID:-desk-clock} "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 170 | tail -1)
python3 - "$N" <<'PY'
import json, re, sys
from pathlib import Path
import numpy as np
from PIL import Image
N = Path(sys.argv[1])
log = (N / "out/plasmashell.log").read_text(errors="replace")
said = (N / "out/rice.log").read_text()
S = {s["name"]: s for s in map(json.loads, (N / "out/states").read_text().splitlines())}
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)) if info != "" and not ok else ""))
    fail |= not ok
def pic(name): return np.asarray(Image.open(N / f"out/{name}.png").convert("RGB"), int)
K = pic("quiet").shape[1] / 1600                # (the shots' pixels per logical one)
def lit(name, box, sky):                        # the share of a box where the sky isn't bare
    x, y, w, h = (round(v * K) for v in box)
    a = pic(name)[y:y + h, x:x + w]
    return float((np.abs(a - sky).sum(axis=2) > 60).mean())
night, day = (24, 34, 70), (226, 232, 238)
rect = lambda b: (b["x"], b["y"], b["w"], b["h"])
place = lambda s, f: S[s]["clock"]["d"]["places"][f]
digits = lambda s: place(s, "monument")["digits"]
still = lambda s: rect(place(s, "still")["box"])
quiet = rect(S["quiet"]["layout"]["clock"])
def ring(s):
    o = place(s, "orbit")
    return (o["x"] - o["r"] - 4, o["y"] - o["r"] - 4, 2 * o["r"] + 8, 2 * o["r"] + 8)
check("the quiet clock first", S["quiet"]["clock"] is None and lit("quiet", quiet, night) > 0.03, lit("quiet", quiet, night))
check("Monument: four digits as wide as the screen", all(lit("monument", d, night) > 0.05 for d in digits("monument")), [lit("monument", d, night) for d in digits("monument")])
check("...where there was only sky", max(lit("quiet", d, night) for d in digits("monument")[:2]) < 0.02 or lit("quiet", quiet, night) > 0, "")
check("...and it's kept", S["monument"]["set"] == "monument")
menu = log.split("ATOM ## menu ")[1].split("ATOM ## menu done")[0] if "ATOM ## menu " in log else ""
check("a right click on a digit is the desktop's", "ATOM desktop menu opened" in menu or lit("menu", (0, 0, 1600, 900), night) > lit("monument", (0, 0, 1600, 900), night) + 0.01, menu[:300])
check("a new wallpaper: it goes along, in the other ink", place("monument-day", "monument")["ink"] == "dark" and all(lit("monument-day", d, day) > 0.05 for d in digits("monument-day")))
check("Orbit: a ring, and the big digits are gone", lit("orbit", ring("orbit"), day) > 0.02 and lit("orbit", digits("monument-day")[0], day) < 0.02, (lit("orbit", ring("orbit"), day), lit("orbit", digits("monument-day")[0], day)))
check("undo: Monument again", S["undone"]["clock"]["face"] == "monument" and lit("undone", digits("undone")[0], day) > 0.05)
check("Still", lit("still", still("still"), day) > 0.03 and lit("still", digits("undone")[0], day) < 0.02, lit("still", still("still"), day))
b = still("figure"); over = (b[0], b[1] - 60, b[2], 58)
check("a module's figure stands on it", lit("figure", over, day) > lit("still", over, day) + 0.004, (lit("figure", over, day), lit("still", over, day)))
check("a face that doesn't load: the quiet clock is there", "this clock doesn't load" in log and lit("broken", rect(S["broken"]["layout"]["clock"]), day) > 0.03)
check("back to the quiet one", S["quiet-again"]["clock"] is None and lit("quiet-again", rect(S["quiet-again"]["layout"]["clock"]), day) > 0.03)
check("a name there isn't: said, nothing changed", "is one of quiet, monument, still, orbit, test.broken, not 'monolith'" in said and re.search(r"exit 1 rice.py desk clock monolith", said), said[-600:])
check("the Theme page's next card, Enter: worn", S["page-worn"]["set"] == "monument" and S["page-worn"]["clock"] and lit("page-worn", digits("page-worn")[0], day) > 0.05, S["page-worn"]["set"])
bad = sorted({x for x in log.splitlines() if re.search(r"(viviatech\.desk|AtomLock|StudioFaces|StudioDesktop|StudioLock|ThemeModel).*(Error|Warning|undefined|not a |Unable|loop)", x) and "broken" not in x})
check("no errors of theirs in the log", not bad, bad[:5])
wrong = [x for x in said.splitlines() if x.startswith("exit ") and not x.startswith("exit 0") and "monolith" not in x]
check("every command went well", not wrong, wrong)
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp -r "$N/out/." "$copy_to/"
exit $rc
