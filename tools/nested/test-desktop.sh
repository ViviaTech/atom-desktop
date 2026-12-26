#!/bin/bash
# The desktop (atom/desk, com.viviatech.desk), for real: a nested Plasma whose whole home is a throwaway one, so `atom desk` and the
# Theme page's cards do what they say. The quiet clock gives way to each face and comes back; a face follows a new wallpaper; a right
# click on its digits opens the desktop's menu (nothing of it is in the way); one that doesn't load leaves the quiet clock there; a
# figure on it (Clawd); undo. More widgets come, stand beside it, go where they're put and on glass, twice the same one, and go again.
#   tools/nested/test-desktop.sh [OUT_DIR]        (copies the log and the shots there)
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
for n, sky, hill in (("night", (24, 34, 70), (14, 18, 34)), ("day", (226, 232, 238), (120, 150, 110))):
    im = Image.new("RGB", (1600, 900), sky)
    ImageDraw.Draw(im).polygon([(0, 900), (0, 800), (900, 760), (1600, 840), (1600, 900)], fill=hill)
    im.save(t / f"walls/{n}.png")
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
python3 - "$HOME" <<'PY'
import json, sys, time
from pathlib import Path
h = Path(sys.argv[1])
(h / ".cache/rice/weather.json").write_text(json.dumps({"place": "Lisbon", "updated": int(time.time()), "now": {"temp": 14, "feels": 12, "code": 3, "day": 0}, "hi": 17, "lo": 9,
    "hours": [{"h": str(x), "temp": 12, "code": 61, "day": 0, "pop": 10} for x in (20, 21, 22, 23)],
    "days": [{"date": f"2026-12-{17 + i}", "code": 2, "hi": 15, "lo": 9} for i in range(6)]}))
f = h / ".config/atom-plasma/settings.json"
cfg = json.loads(f.read_text())
cfg["modules"] |= {"claude": {"mode": "on", "config": {"clawd_desk": False}}, "update_check": {"mode": "off"}}
f.write_text(json.dumps(cfg))
PY
start_plasma 9
W=$HOME/Pictures/Wallpapers
at() {      # what's on the desktop and where (what the shell reads), and a picture of it; the pointer rests in the picture's corner
    settled 0.2; $F move 1590 300 wait "${2:-2600}"
    python3 - "$1" >> "$N/out/states" <<'PY'
import json, os, sys
h = os.path.expanduser("~/")
d = json.load(open(h + ".local/state/rice/desktop-Virtual-0.json"))
print(json.dumps({"name": sys.argv[1], "on": {e["id"]: e for e in d["widgets"]}, "set": json.load(open(h + ".config/atom-plasma/settings.json")).get("desk") or {}}))
PY
    case $(date +%-S) in 59|0|1) sleep 2.5;; esac       # (a minute turning: its digit is on its way out)
    shot "$1"
}
R "$W/night.png" --screen all
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "desktops().forEach(d => { const g = screenGeometry(d.screen); if (!d.widgets('com.viviatech.desk').length) d.addWidget('com.viviatech.desk', g.width - 31, g.height - 31, 1, 1) }); locked = false" >/dev/null
sleep 2
at quiet
R desk clock monument;       at monument
mark "menu"
X=$(python3 -c "import json, os; c = json.load(open(os.path.expanduser('~/.local/state/rice/desktop-Virtual-0.json')))['widgets'][0]['face']['d']['place']['digits'][1]; print(round(c[0] + c[2] / 2), round(c[1] + c[3] / 2))")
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
mark "more"
R desk add weather; R desk add system rings; at more
R desk move weather top left; R set desk.weather.back glass; at moved
R desk add clock; R set desk.clock-2.face orbit; R desk size "clock 2" 0.6; at two
R desk remove clock-2; R desk remove weather; R desk remove rings; R desk remove clock; at bare
R undo;                      at clock-back
mark "page"
qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post themeOpen "{\"tab\":\"desk\",\"at\":$(date +%s)}" >/dev/null
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu
$F wait 4000; shot page
$F key 106 wait 500; shot page-next; $F key 28 wait 2600; shot page-chosen; $F key 1 wait 500 key 1 wait 1200
at page-worn
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(WALLS="$t/walls" ATOM_NESTED_ID=${ATOM_NESTED_ID:-desktop} "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 170 | tail -1)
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
def pic(name): return np.asarray(Image.open(N / f"{name}.png").convert("RGB"), int)
K = pic("quiet").shape[1] / 1600                # (the shots' pixels per logical one)
def lit(name, box, sky=(226, 232, 238)):        # the share of a box where the sky isn't bare
    x, y, w, h = (round(max(0, v) * K) for v in box)
    a = pic(name)[y:y + h, x:x + w]
    return float((np.abs(a - sky).sum(axis=2) > 60).mean())
night = (24, 34, 70)
rect = lambda b: (b["x"], b["y"], b["w"], b["h"])
box = lambda s, wid="clock": rect(S[s]["on"][wid]["box"])
place = lambda s: S[s]["on"]["clock"]["face"]["d"]["place"]
face = lambda s: S[s]["on"]["clock"]["face"]["key"]
digits = lambda s: place(s)["digits"]
def off(a, b): return a[0] >= b[0] + b[2] or b[0] >= a[0] + a[2] or a[1] >= b[1] + b[3] or b[1] >= a[1] + a[3]
check("the quiet clock first", face("quiet") == "quiet" and lit("quiet", box("quiet"), night) > 0.015, lit("quiet", box("quiet"), night))
check("Monument: four digits as wide as the screen", all(lit("monument", d, night) > 0.05 for d in digits("monument")), [lit("monument", d, night) for d in digits("monument")])
check("...where there was only sky", max(lit("quiet", d, night) for d in digits("monument")[:2]) < 0.02, [lit("quiet", d, night) for d in digits("monument")[:2]])
check("...and it's kept", S["monument"]["set"] == {"clock": {"face": "monument"}}, S["monument"]["set"])
menu = log.split("ATOM ## menu ")[1].split("ATOM ## menu done")[0] if "ATOM ## menu " in log else ""
everything = (0, 0, 1600, 900)
check("a right click on a digit is the desktop's", "ATOM desktop menu opened" in menu or lit("menu", everything, night) > lit("monument", everything, night) + 0.01, menu[:300])
check("a new wallpaper: it goes along, in the other ink", place("monument-day")["ink"] == "dark" and all(lit("monument-day", d) > 0.05 for d in digits("monument-day")))
check("Orbit: a ring, and the big digits are gone", lit("orbit", box("orbit")) > 0.02 and lit("orbit", digits("monument-day")[0]) < 0.02, (lit("orbit", box("orbit")), lit("orbit", digits("monument-day")[0])))
check("undo: Monument again", face("undone") == "monument" and lit("undone", digits("undone")[0]) > 0.05)
check("Still", lit("still", box("still")) > 0.03 and lit("still", digits("undone")[0]) < 0.02, lit("still", box("still")))
b = box("figure"); over = (b[0], b[1] - 60, b[2], 58)
check("a module's figure stands on it", lit("figure", over) > lit("still", over) + 0.004, (lit("figure", over), lit("still", over)))
check("a face that doesn't load: the quiet clock is there", "this clock doesn't load, the quiet one stays" in log and lit("broken", box("broken")) > 0.015, lit("broken", box("broken")))
check("back to the quiet one", face("quiet-again") == "quiet" and lit("quiet-again", box("quiet-again")) > 0.015)
check("a name there isn't: said, nothing changed", re.search(r"is one of quiet, .*not 'monolith'", said) and re.search(r"exit 1 rice.py desk clock monolith", said), said[-600:])
new = {w: box("more", w) for w in ("clock", "weather", "rings")}
check("two more, each beside the others", all(lit("more", b) > 0.02 for b in new.values()) and all(off(new[a], new[b]) for a, b in (("clock", "weather"), ("clock", "rings"), ("weather", "rings"))), new)
check("...where there was only sky", max(lit("quiet-again", new[w]) for w in ("weather", "rings")) < 0.002, [lit("quiet-again", new[w]) for w in ("weather", "rings")])
b = box("moved", "weather")
check("put at the top left, on glass", b[0] < 200 and b[1] < 200 and lit("moved", (b[0] + 20, b[1] + 20, b[2] - 40, b[3] - 40)) > 0.5, (b, lit("moved", b)))
check("...and what's left closes up", box("moved", "rings")[1] < new["rings"][1], box("moved", "rings"))
o = box("two", "clock-2")
check("a second clock, with a face and a size of its own", (S["two"]["on"]["clock-2"]["face"]["key"], face("two")) == ("orbit", "quiet") and lit("two", o) > 0.01 and o[2] < 0.75 * box("orbit")[2] and off(o, box("two")), o)
check("all of them gone: a bare desktop", [e for e in S["bare"]["on"] if e != "music"] == [] and lit("bare", (0, 0, 1600, 740)) == 0, (list(S["bare"]["on"]), lit("bare", (0, 0, 1600, 740))))
check("undo: the clock is back, and only that", {"clock"} <= set(S["clock-back"]["on"]) <= {"clock", "music"} and lit("clock-back", box("clock-back")) > 0.015, S["clock-back"]["on"].keys())
check("the Theme page's next card, Enter: worn", S["page-worn"]["set"].get("clock") == {"face": "monument"} and lit("page-worn", digits("page-worn")[0]) > 0.05, S["page-worn"]["set"])
bad = sorted({x for x in log.splitlines() if re.search(r"(viviatech\.desk|qml/Atom/desk|AtomLock|StudioFaces|StudioDesktop|StudioLock|ThemeModel).*(Error|Warning|undefined|not a |Unable|loop)", x) and "broken" not in x})
check("no errors of theirs in the log", not bad, bad[:5])
wrong = [x for x in said.splitlines() if x.startswith("exit ") and not x.startswith("exit 0") and "monolith" not in x]
check("every command went well", not wrong, wrong)
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp -r "$N/out/." "$copy_to/"
exit $rc
