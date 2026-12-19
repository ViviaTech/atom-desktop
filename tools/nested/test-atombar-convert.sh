#!/bin/bash
# Converting KDE's panel to an Atom bar (docs/taskbar/LEDGER.md P2.4, `rice.py bar convert`) in a nested Plasma: a bar
# as Atom's are today (org.kde.panel, Panel Colorizer, spacers between the islands; tools/nested/bar-applets.sh) with
# a global shortcut on the status widget; the dry run's plan; the conversion (atom/bar.py convert(), the backup into a
# scratch folder: the new bar takes the widgets over itself, Plasma's panel-to-panel move); the Atom bar it made
# (islands, the same widget ids with their config and shortcut, no spacers or Colorizer, the old panel gone); then the
# backup put back (plasmashell stopped, files copied, started: what undo() does) brings
# KDE's panel back.
#   tools/nested/test-atombar-convert.sh [OUT_DIR]
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
repo=$(cd "$here/../.." && pwd)
t=$(mktemp -d)
wall=$(ls /usr/share/wallpapers/*/contents/images/*.{png,jpg} 2>/dev/null | head -1)
pins="preferred://filemanager,applications:org.kde.konsole.desktop,applications:zen.desktop"
source "$here/bar-applets.sh"
bar_applets 0 1 50 "$wall" "$pins" com.atom.test.probe > "$t/appletsrc"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=48\n' > "$N/config/plasmashellrc"
start_plasma 10
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }
js 'panelById(1).widgets("com.viviatech.status")[0].globalShortcut = "Meta+Alt+V"; print("shortcut set")' >> "$N/out/app.log"
sleep 2
shot before
py() { python3 - "$REPO" "$T" "$N" "$1" >> "$N/out/app.log" <<'PY'
import json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from atom import bar
bar.BACKUPS, bar.CONFIG = Path(sys.argv[2]) / "backups", Path(sys.argv[3]) / "config"
if sys.argv[4] == "plan":
    print("plan " + json.dumps(bar.convert(1, dry=True)))
else:
    print("converted " + json.dumps(bar.convert(1)))
PY
}
mark "plan"; py plan
mark "convert"; py convert; sleep 6; shot after; sleep 6; shot settled
# the shell's host went with the old panel: the clock's calendar still opens on the sheet (Shell.host(), from the bar)
mark "calendar"; $F move 2170 1228 wait 200 move 2171 1229 wait 300 click wait 1500; shot calendar
mark "calendar closed"; $F move 2170 1228 wait 200 click wait 1000
new=$(grep -o '"id": [0-9]*' "$N/out/app.log" | tail -1 | grep -o '[0-9]\+')
js "print('after ' + JSON.stringify(panels().map(p => ({id: p.id, type: p.type, location: p.location, height: p.height, widgets: p.widgets().map(w => w.type)}))))" >> "$N/out/app.log"; echo >> "$N/out/app.log"
# (one print per script: evaluateScript hands back what a script printed with no line breaks between)
js "var g = panelById($new).widgets('com.viviatech.glimpse')[0]; g.currentConfigGroup = ['General']; print('glimpse ' + g.readConfig('launchers'))" >> "$N/out/app.log"
echo >> "$N/out/app.log"
js "print('key ' + panelById($new).widgets('com.viviatech.status')[0].globalShortcut)" >> "$N/out/app.log"
echo >> "$N/out/app.log"
mark "undo"
stop_plasma
b=$(ls -d "$T"/backups/bars-* | head -1)
cp "$b"/* "$N/config/"
start_plasma 10
js "print('undone ' + JSON.stringify(panels().map(p => ({id: p.id, type: p.type, widgets: p.widgets().length}))))" >> "$N/out/app.log"; echo >> "$N/out/app.log"
shot undone
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(T="$t" ATOM_NESTED_W=2560 ATOM_NESTED_H=1440 ATOM_NESTED_SCALE=1.15 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 150 | tail -1)
python3 - "$N" <<'PY'
import json, os, re, sys
N = sys.argv[1]
log = open(f"{N}/out/plasmashell.log", errors="replace").read()
app = open(f"{N}/out/app.log", errors="replace").read() if os.path.exists(f"{N}/out/app.log") else ""
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)) if info and not ok else ""))
    fail |= not ok
def grab(tag):
    m = re.search(r"^%s (.*)$" % tag, app, re.M)
    try:
        return json.loads(m.group(1)) if m else None
    except ValueError:
        return m.group(1)
plan = grab("plan")
ids = lambda p: [i["id"] for z in ("start", "center", "end") for i in p["layout"]["zones"][z]]
check("the dry run plans today's islands", isinstance(plan, dict) and ids(plan) == ["launcher", "pins", "probe", "meters", "status", "clock"]
      and plan["layout"]["zones"]["start"][0]["props"] == {"role": "jewel"}, plan and ids(plan))
check("...dropping the spacers, Colorizer and the shell's host (the bar hosts the shell itself)", isinstance(plan, dict)
      and sorted(d["type"] for d in plan["dropped"]) == ["com.viviatech.shell", "luisbocanegra.panel.colorizer"] + ["org.kde.plasma.panelspacer"] * 5
      and plan["layout"]["stash"] == [], plan and plan["dropped"])
check("...with the status widget's shortcut", isinstance(plan, dict)
      and any(w["shortcut"] == "Meta+Alt+V" for w in plan["widgets"] if w["type"] == "com.viviatech.status"), "")
c = grab("converted")
check("the conversion made an Atom bar and took a backup", isinstance(c, dict) and c.get("removed") is True and "backup" in c, c)
after = grab("after")
atom = [p for p in (after or []) if p["type"] == "com.viviatech.bar"]
check("KDE's panel is gone, one Atom bar in its place", isinstance(after, list) and len(after) == 1 and len(atom) == 1
      and atom[0]["location"] == "bottom" and atom[0]["height"] == 48, after)
if atom:
    ws = atom[0]["widgets"]
    check("its widgets came along, without spacers or Colorizer", "org.kde.plasma.panelspacer" not in ws
          and "luisbocanegra.panel.colorizer" not in ws and "com.viviatech.shell" not in ws and len(ws) == 10, ws)
    r = [json.loads(x) for x in re.findall(r"ATOM bar %d (\{.*\})" % c["id"], log)] if isinstance(c, dict) else []
    rep = r[-1] if r else None
    check("it lays out the same islands", rep is not None and [i["id"] for i in rep["islands"]] == ids(plan)
          and rep["style"] == "islands", rep and [i["id"] for i in rep["islands"]])
    moved = [w["old"] for w in plan["widgets"]] if isinstance(plan, dict) else []
    check("the widgets moved over with their ids (Plasma's panel-to-panel move)", isinstance(c, dict)
          and sorted(c.get("widgets", [])) == sorted(moved) and rep is not None
          and sorted([x[0] for i in rep["islands"] for x in i["items"]] + rep["stash"]) == sorted(moved), (c, moved))
    check("...and draw in its window (none left in the old panel's)", rep is not None and rep.get("lost") == [], rep and rep.get("lost"))
    pins = next((i for i in rep["islands"] if i["id"] == "pins"), None) if rep else None
    check("Glimpse shows its pins (its settings came along live)", pins is not None and pins["len"] >= 3 * 30, pins)
check("Glimpse kept its pins (config copied)", grab("glimpse") == "preferred://filemanager,applications:org.kde.konsole.desktop,applications:zen.desktop",
      grab("glimpse"))
check("the status widget kept its shortcut", grab("key") == "Meta+Alt+V", grab("key"))
cal = log.split("ATOM ## calendar ", 1)[1].split("ATOM ## calendar closed")[0] if "ATOM ## calendar " in log else ""
check("the clock's calendar opens on the sheet (the shell hosted without its old host)", 'shell kind "calendar"' in cal
      and re.search(r"ATOM sheet window \S+ active true", cal) is not None, cal[-600:])
und = grab("undone")
check("putting the backup back brings KDE's panel back", isinstance(und, list) and any(p["type"] == "org.kde.panel" and p["widgets"] >= 15 for p in und)
      and not any(p["type"] == "com.viviatech.bar" for p in und), und)
errs = [l for l in log.splitlines() if ("AtomBar" in l or "com.viviatech.bar" in l) and ("rror" in l or "Cannot" in l)]
check("no QML errors from the bar", not errs, "\n".join(errs[:8]))
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
rm -rf "$t"
exit $rc
