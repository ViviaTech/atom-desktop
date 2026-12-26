#!/bin/bash
# What people add to Atom (docs/ADDONS.md), for real: a nested Plasma whose whole home is a throwaway one, where every example of
# docs/examples is added, worn, pressed, switched off and taken away again while the desktop runs. Units go to a stand-in for
# systemctl (what it was asked: out/systemctl.log).
#   tools/nested/test-addons.sh [OUT_DIR]        (copies the logs and shots there; ATOM_LOOK_WALL=PICTURE: on that wallpaper)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
export ATOM_NESTED_LOCK=1        # (nothing real is written, and no system bus)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
python3 - "$t" "${ATOM_LOOK_WALL:-}" <<'PY'
import json, shutil, sys
from pathlib import Path
from PIL import Image
t = Path(sys.argv[1])
(t / "walls").mkdir()
if sys.argv[2]:
    Image.open(sys.argv[2]).convert("RGB").save(t / "walls/wall.png")
else:
    im = Image.new("RGB", (16, 9))
    im.putdata([tuple(round(a + (b - a) * (x / 16 * 0.4 + y / 9 * 0.6)) for a, b in zip((24, 20, 60), (240, 90, 120))) for y in range(9) for x in range(16)])
    im.resize((1600, 900), Image.BICUBIC).save(t / "walls/wall.png")
one = lambda i, n, **p: {"id": i, "items": n, "props": p}
ws = {2: "com.viviatech.launcher", 3: "com.viviatech.button", 4: "com.viviatech.glimpse", 5: "com.you.cups", 6: "com.viviatech.status", 7: "com.viviatech.clock", 8: "com.atom.test.probe"}
layout = {"version": 1, "zones": {"start": [one("go", [2], role="jewel"), one("mine", [3]), one("pins", [4])], "center": [one("probe", [8])],
                                  "end": [one("cups", [5]), one("status", [6]), one("time", [7])]}, "stash": []}
(t / "appletsrc").write_text("\n".join(
    ["[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n"]
    + [f"[Containments][1][Applets][{i}]\nimmutability=1\nplugin={w}\n" for i, w in ws.items()]
    + ["[Containments][1][Applets][3][Configuration][General]\nbutton=you.downloads\n",
       f"[Containments][1][General]\nAppletOrder={';'.join(map(str, ws))}\nLayout={json.dumps(layout, separators=(',', ':'))}\nStyle=islands\n",
       "[Containments][40]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=0\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n"]))
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/home.sh"
own_home
printf '#!/bin/bash\necho "$*" >> "%s/out/systemctl.log"\n' "$N" > "$N/bin/systemctl"; chmod +x "$N/bin/systemctl"
export PATH="$N/bin:$PATH" XDG_DOWNLOAD_DIR="$HOME/Downloads"
mkdir -p "$HOME/Downloads"
EX=$REPO/docs/examples
sheet() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post sheet "{\"kind\":\"$1\"}" >/dev/null; sleep "${2:-1.6}"; }
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }
# where a widget of the bar is: applet, how far along it (0-1)
at() { grep -o "ATOM bar 1 {.*}" "$L" | tail -1 | sed 's/^ATOM bar 1 //' | python3 -c "
import json, sys; x = next((x for i in json.load(sys.stdin)['islands'] for x in i['items'] if x[0] == $1), None); print(round(x[2] + x[4] / 2) if x and x[4] > 4 else '')"; }
bar() { echo "$1 $(for i in 3 5; do printf '%s ' "$i:$(at $i)"; done)" >> "$N/out/bar.log"; }
state() {
    python3 - "$1" "$REPO" >> "$N/out/states" <<'PY'
import json, os, sys
from pathlib import Path
sys.path.insert(0, sys.argv[2])
from atom import addons, bar, modules, options, screens, util
s = screens.screens()[0]
there = lambda p: sorted(f.name for f in Path(p).expanduser().glob("*") if "you" in f.name)
desk = util.load_json(util.STATE / "desktop-Virtual-0.json", {}).get("widgets") or []
print(json.dumps({"name": sys.argv[1], "desk": {e["id"]: e.get("box") for e in desk}, "on": [a.id for a in addons.every() if not a.own and modules.is_enabled(a)], "things": [t.key for k in addons.KINDS for t in addons.things(k) if not t.addon.own],
                  "wears": {p: options.get(p, s["id"]) for p in ("taskbar.material", "panels.material", "desk.clock.face", "motion.ring")}, "style": [b.get("style") for b in bar.bars()],
                  "links": there("~/.local/share/plasma/plasmoids") + there("~/.config/systemd/user") + there("~/.config/atom-plasma/addons"),
                  "left": [k for k in ("you",) if k in json.dumps(util.load_json(util.SETTINGS, {}))], "errors": [str(x) for x in addons.store.problems()]}))
PY
}
# the taskbar's two, before the desktop starts (the others come while it runs)
for k in bar button; do R addon add "$EX/$k" --yes; done
start_plasma 9
js "desktops().forEach(d => { const g = screenGeometry(d.screen); if (!d.widgets('com.viviatech.desk').length) d.addWidget('com.viviatech.desk', g.width - 31, g.height - 31, 1, 1) }); locked = false" >/dev/null
R "$HOME/Pictures/Wallpapers/wall.png" --screen all
settled 2; $F move 800 300 wait 1500
state start; bar start; shot start
mark adding
for k in material face ring style figure widget strip switch panel; do R addon add "$EX/$k" --yes; done
settled 1; state added
R modules set you.daylight from 0; R modules disable claude; settled 1.5
mark strip; shot strip
mark cups; x=$(at 5); $F move "$x" 870 wait 300 move $((x + 1)) 871 wait 300 click wait 1500; shot cups
grep -o 'ATOM shell [a-z]* .*' "$L" | tail -3 >> "$N/out/app.log"
# (its panel stands on the right, over the widget: One more is its last row)
$F key 15 wait 200 key 28 wait 500 key 28 wait 700; shot cups-two
$F key 1 wait 900
js "var w = panelById(1).widgetById(5); w.currentConfigGroup = ['General']; print('cups ' + w.readConfig('cups'))" >> "$N/out/app.log"
mark panel; R open you.focus; sleep 1.8; shot panel; $F key 28 wait 500 key 28 wait 900; shot panel-on; $F key 1 wait 900
mark key; $F keydown 125 key 33 keyup 125 wait 1500; $F key 1 wait 900              # Meta+F
mark button; x=$(at 3); touch "$HOME/Downloads/something.txt"; sleep 1.5; $F move "$x" 870 wait 300 move $((x + 1)) 871 wait 1200; shot button
$F move 800 300 wait 600
mark material; R material --screen all --part taskbar,launcher,panels,windows,keyboard you.ember; settled 1.5; state material; shot material
mark control; sheet control 2.2; shot control; $F key 1 wait 900
mark style; R bar style you.slate; settled 2; bar style; shot style
mark face; R desk clock you.corner; settled 2.5; $F move 1590 300 wait 1500; shot face
R addon off you.corner; settled 2.5; state face-off; shot face-off
R addon on you.corner; settled 2.5; shot face-on
R modules set you.sprout words "Drink some water"; settled 1.5; shot figure
mark widget; R desk add countdown; R set desk.you.countdown.what "Atom 3"; settled 1.5; $F move 1590 300 wait 1500; shot widget; state widget
mark ring; R selector you.brackets; settled 1; state worn
sheet control 2.2; $F key 15 wait 500 key 108 wait 700; shot ring; $F key 1 wait 900
mark switch; R addon on you.awake; settled 0.5; R addon off you.awake; settled 0.5
mark off; R addon off you.cups; R addon off you.daylight; settled 1.5; state off; bar off; shot off
R addon on you.cups; settled 1.5; bar on-again
mark changed; echo "// somebody else's line" >> "$(readlink -f "$HOME/.config/atom-plasma/addons/you.cups/now")/plasmoid/contents/ui/main.qml"
R addon list; settled 1.5; state changed; bar changed
mark gone
for k in cups downloads ember corner brackets slate sprout countdown daylight awake focus; do R addon remove "you.$k"; done
settled 2.5; state gone; $F move 1590 300 wait 1500; shot gone
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(WALLS="$t/walls" ATOM_NESTED_KEYS=1 ATOM_NESTED_ID=${ATOM_NESTED_ID:-addons} "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 170 | tail -1)
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp -r "$N/out/." "$copy_to/"
python3 - "$N" <<'PY'
import json, re, sys
from pathlib import Path
import numpy as np
from PIL import Image
N = Path(sys.argv[1]) / "out"
log, said, app = ((N / f).read_text(errors="replace") for f in ("plasmashell.log", "rice.log", "app.log"))
S = {s["name"]: s for s in map(json.loads, (N / "states").read_text().splitlines())}
bar = {ln.split()[0]: dict(x.split(":") for x in ln.split()[1:]) for ln in (N / "bar.log").read_text().splitlines()}
asked = (N / "systemctl.log").read_text().splitlines()
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)[:900]) if info != "" and not ok else ""))
    fail |= not ok
def differ(a, b, box):                          # the share of a box (logical px) that isn't the same in two shots
    pics = [np.asarray(Image.open(N / f"{n}.png").convert("RGB"), int) for n in (a, b)]
    k = pics[0].shape[1] / 1600
    x, y, w, h = (round(v * k) for v in box)
    p, q = (a[y:y + h, x:x + w] for a in pics)
    return float((np.abs(p - q).sum(axis=2) > 40).mean())
ALL = ["you." + n for n in "awake brackets corner countdown cups daylight downloads ember focus slate sprout".split()]
check("the taskbar's two are there as it starts", bar["start"]["3"] and bar["start"]["5"], bar)
check("they are all added, and all but one are on: it says so itself", S["added"]["on"] == [n for n in ALL if n != "you.awake"], S["added"]["on"])
check("...nothing is said against any", not S["added"]["errors"], S["added"]["errors"])
check("a piece of the top strip draws there", differ("start", "strip", (0, 0, 1600, 10)) > 0.005, differ("start", "strip", (0, 0, 1600, 10)))
check("a click on the widget opens its own panel", 'ATOM shell kind "you.cups"' in log)
check("...whose button is the keys' too, and it keeps what it counted", "cups 2" in app, app)
part = lambda a: (re.search(rf"ATOM ## {a} \d+\n(.*?)(?=qml: ATOM ## |\Z)", log, re.S) or [""] * 2)[1]
check("a panel with no widget opens by its name", 'ATOM shell kind "you.focus"' in part("panel"), part("panel")[-600:])
check("...its button is what the keys start on", differ("panel", "panel-on", (1150, 300, 450, 500)) > 0.005, differ("panel", "panel-on", (1150, 300, 450, 500)))
check("...and by the key it asks for", 'ATOM shell kind "you.focus"' in part("key"), part("key")[-600:])
check("a button sees what happens in its folder", differ("cups-two", "button", (90, 860, 60, 40)) > 0.005, differ("cups-two", "button", (90, 860, 60, 40)))
check("the material is worn everywhere it was asked to be", {S["material"]["wears"][k] for k in ("taskbar.material", "panels.material")} == {"you.ember"} and differ("button", "material", (1450, 858, 150, 42)) > 0.3,
      (S["material"]["wears"], differ("button", "material", (1450, 858, 150, 42))))
check("the taskbar has the new style", S["worn"]["style"] == ["you.slate"] and bar["style"]["5"] != bar["start"]["5"], (S["worn"]["style"], bar))
check("the clock's face and the ring too", (S["worn"]["wears"]["desk.clock.face"], S["worn"]["wears"]["motion.ring"]) == ("you.corner", "you.brackets"), S["worn"]["wears"])
check("...the clock is another one", differ("style", "face", (900, 40, 700, 220)) > 0.02)
check("...off, the clock is as it was; on again, it's there again, and the settings kept it", S["face-off"]["wears"]["desk.clock.face"] == S["start"]["wears"]["desk.clock.face"] and differ("style", "face-off", (900, 40, 700, 220)) < 0.01
      and differ("face", "face-on", (900, 40, 700, 220)) < 0.02, (S["face-off"]["wears"], differ("style", "face-off", (900, 40, 700, 220)), differ("face", "face-on", (900, 40, 700, 220))))
check("what the figure says shows under it", differ("face", "figure", (900, 200, 700, 120)) > 0.001, differ("face", "figure", (900, 200, 700, 120)))
b = S["widget"]["desk"].get("you.countdown")
box = b and (b["x"], b["y"], b["w"], b["h"])
check("a widget stands on the desktop, where there was nothing", box and "you.countdown" not in S["face-off"]["desk"] and differ("figure", "widget", box) > 0.02, (S["widget"]["desk"], box and differ("figure", "widget", box)))
check("the switch starts what it brings and stops it", [a for a in asked if "able --now" in a][:2] == ["--user enable --now you-awake.service", "--user disable --now you-awake.service"], asked)
check("off: the widget is off the taskbar", not bar["off"]["5"] and bar["on-again"]["5"], bar)
check("...its panel and the strip aren't there either", not {"you.cups", "you.daylight"} & set(S["off"]["things"]), S["off"]["things"])
check("one whose files changed by themselves is off the taskbar, and linked nowhere", not bar["changed"]["5"] and "you.cups" not in S["changed"]["on"] and "com.you.cups" not in S["changed"]["links"], (bar, S["changed"]))
check("...while a switch stays, to put it on again", "you.awake" in S["off"]["things"], S["off"]["things"])
g = S["gone"]
check("taken away: nothing of them is left", not (g["on"] or g["things"] or g["links"] or g["left"] or g["errors"]), g)
check("...and what wore them is as it was", g["wears"] == S["start"]["wears"] and g["style"] == S["start"]["style"], (g["wears"], g["style"]))
bad = sorted({x for x in log.splitlines() if re.search(r"(addons/you\.|viviatech|qml/(Atom|Rice|AtomBar|AtomLock)/).*(Error|undefined|not a |Unable|Cannot|loop|no signal)", x) or "Atom has no setting" in x})
check("no errors of theirs or of Atom's in the log", not bad, bad[:6])
wrong = [x for x in said.splitlines() if x.startswith("exit ") and not x.startswith("exit 0")]
check("every command went well", not wrong, wrong)
sys.exit(fail)
PY
rc=$?
rm -rf "${N:?}/home"
exit $rc
