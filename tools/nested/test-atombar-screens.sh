#!/bin/bash
# Atom bars and screens (docs/taskbar/LEDGER.md P2.3) in a nested Plasma with two screens: the main screen holds an
# Atom bar, the second none. atom/bar.py ensure() (what reconcile runs on every screen change) gives the second
# screen a bar like the main one; the user deletes it and ensure() leaves that screen alone from then on; Plasma's
# "Add Panel > Atom Taskbar" (the layout template `rice.py install` writes, loaded here by scripting's loadTemplate,
# the menu's own path) makes today's bar; each bar posts its health on the Bus and the doctor's checks read it (a
# style that doesn't load included); then one of Atom's KDE-era bars (KDE's panel with Panel Colorizer) turns up on the
# second screen and ensure() converts it like the main one. The registry of bars Atom made and the conversion's backup
# go to scratch files, never the real ones.
#   tools/nested/test-atombar-screens.sh [OUT_DIR]
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
repo=$(cd "$here/../.." && pwd)
t=$(mktemp -d)
layout='{"version":1,"zones":{"start":[{"id":"go","items":[2],"props":{"role":"jewel"}}],"center":[],"end":[{"id":"time","items":[3,4,5],"props":{}}]},"stash":[]}'
cat > "$t/appletsrc" <<EOF
[Containments][1]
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

[Containments][1][Applets][4]
immutability=1
plugin=org.kde.plasma.digitalclock

[Containments][1][Applets][5]
immutability=1
plugin=com.atom.test.probe

[Containments][1][General]
AppletOrder=2;3;4;5
Layout=$layout
Style=islands

[Containments][10]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][11]
activityId=
formfactor=0
immutability=1
lastScreen=1
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
EOF
# the "Add Panel" template, as rice.py install writes it (into the nested data dir)
python3 - "$repo" "$t/template" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from atom import bar
for rel, text in bar.layout_template({"modules": {"tiling": {"mode": "on"}}}).items():
    f = Path(sys.argv[2]) / rel
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(text)
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
mkdir -p "$N/data/plasma/layout-templates"
rm -rf "$N/data/plasma/layout-templates/com.viviatech.bar.taskbar"
cp -r "$T/template" "$N/data/plasma/layout-templates/com.viviatech.bar.taskbar"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=49\n' > "$N/config/plasmashellrc"
start_plasma 10
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }
peek() { echo "health $1 $(qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Peek "atombar:$1")" >> "$N/out/app.log"; }
# atom/bar.py with the nested screens and a scratch registry
py() { python3 - "$REPO" "$T" "$1" "$N" >> "$N/out/app.log" <<'PY'
import json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from atom import bar
bar.REGISTRY = Path(sys.argv[2]) / "bars.json"
bar.BACKUPS, bar.CONFIG = Path(sys.argv[2]) / "backups", Path(sys.argv[4]) / "config"
ss = [{"screen": i, "id": "D" + str(i), "name": "Virtual-%d" % i, "ui": 1.0, "display": {}} for i in (0, 1)]
cfg = {"modules": {"tiling": {"mode": "on"}}}
if sys.argv[3] == "ensure":
    print("ensure " + json.dumps(bar.ensure(ss, cfg)))
    print("registry " + bar.REGISTRY.read_text().replace("\n", " ") if bar.REGISTRY.exists() else "registry none")
else:
    print("checks " + json.dumps(bar.checks(ss)))
PY
}
mark "loaded"; peek 1
mark "ensure"; py ensure; sleep 4
new=$(grep -o 'ensure \[[0-9]*\]' "$N/out/app.log" | head -1 | grep -o '[0-9]\+')
peek "$new"
mark "deleted"
js "panelById($new).remove(); print('removed $new')" >> "$N/out/app.log"
sleep 3
py ensure; sleep 2
mark "template"
js 'loadTemplate("com.viviatech.bar.taskbar"); print("template " + panels().filter(p => p.type === "com.viviatech.bar").map(p => p.id + "@" + p.screen + ":" + p.location + ":" + p.height).join(" "))' >> "$N/out/app.log"
sleep 5
tid=$(js 'print(panels().filter(p => p.type === "com.viviatech.bar" && p.id !== 1).map(p => p.id).join(" "))')
echo "template bar $tid" >> "$N/out/app.log"
peek "$tid"
mark "checks"; py checks
mark "broken"
js 'var p = panelById(1); p.currentConfigGroup = ["General"]; p.writeConfig("Style", "nope"); p.reloadConfig(); print("broken")' >> "$N/out/app.log"
sleep 2; peek 1; py checks
js 'var p = panelById(1); p.currentConfigGroup = ["General"]; p.writeConfig("Style", "islands"); p.reloadConfig()' >/dev/null
sleep 2
mark "returning"
js 'var p = new Panel("org.kde.panel"); p.screen = 1; p.location = "bottom"; p.height = 49; ["com.viviatech.launcher", "org.kde.plasma.panelspacer", "com.viviatech.clock", "luisbocanegra.panel.colorizer"].forEach(function (t) { p.addWidget(t) }); print("kde panel " + p.id)' >> "$N/out/app.log"
echo >> "$N/out/app.log"
sleep 3
py ensure; sleep 3
js 'print("after " + JSON.stringify(panels().map(function (p) { return [p.id, p.type, p.screen, p.location, p.widgets().map(function (w) { return w.type }).length] })))' >> "$N/out/app.log"
echo >> "$N/out/app.log"
shot end
# System Settings > Global Theme > Atom Desktop, with "Desktop and window layout" ticked (and a new profile's first start)
mark "theme"
mkdir -p "$N/data/plasma/look-and-feel"; ln -sfn "$REPO/lnf/com.viviatech.rice" "$N/data/plasma/look-and-feel/com.viviatech.rice"
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.loadLookAndFeelDefaultLayout com.viviatech.rice >/dev/null
sleep 12
js 'print("theme " + JSON.stringify(panels().map(function (p) { return [p.id, p.type, p.screen, p.location, p.widgets().map(function (w) { return w.type }).length] })) + " " + desktops().map(function (d) { return d.wallpaperPlugin }).join(","))' >> "$N/out/app.log"
echo >> "$N/out/app.log"
shot theme
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(T="$t" ATOM_NESTED_OUTPUTS=2 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 170 | tail -1)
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
def phase(name):
    return next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(name)), "")
def last(text, bar):
    found = [json.loads(x) for x in re.findall(r"ATOM bar %s (\{.*\})" % bar, text)]
    return found[-1] if found else None
def health(bar):
    found = re.findall(r"health %s (\{.*\})" % bar, app)
    return [json.loads(x) for x in found]
islands = lambda r: [(i["id"], [x[1] for x in i["items"]]) for i in r["islands"]] if r else None
h1 = health(1)
check("a running bar posts its health on the Bus", bool(h1) and h1[0]["style"] == "islands" and h1[0]["failed"] is False
      and h1[0]["islands"] == 2, h1)
ens = re.findall(r"ensure (\[.*\])", app)
made = json.loads(ens[0]) if ens else []
check("ensure() gives the second screen a bar", len(made) == 1, app[:400])
if made:
    main, new = last(log, 1), last(phase("ensure"), made[0])
    check("on the second screen, like the main one (islands, widgets, style)", new is not None and new["screen"] == "Virtual-1"
          and islands(new) == islands(main) and new["style"] == "islands", (new and new["screen"], islands(new), islands(main)))
    reg = re.findall(r"registry (.*)", app)
    kept = lambda text: (json.loads(text)["made"], json.loads(text)["declined"])
    check("and remembers it made it", bool(reg) and kept(reg[0]) == ({"D1": made[0]}, []), reg)
    check("a deleted bar stays deleted (the screen is declined, no new bar)", len(ens) > 1 and json.loads(ens[1]) == []
          and len(reg) > 1 and kept(reg[1]) == ({}, ["D1"]), (ens, reg))
tm = re.search(r"template bar (\d+)", app)
check("Add Panel > Atom Taskbar makes an Atom bar", bool(tm), re.findall(r"template .*", app))
if tm:
    tb = last(log, tm.group(1))
    check("with today's islands", tb is not None and [i["id"] for i in tb["islands"]] == ["launcher", "pins", "meters", "status", "clock"],
          islands(tb))
    th = health(tm.group(1))
    # (islands that show: in a nested session some of today's widgets have nothing to show)
    check("which posts its health too", bool(th) and th[-1]["style"] == "islands" and th[-1]["islands"] >= 4, th)
ck = [json.loads(x) for x in re.findall(r"checks (\[.*\])", app)]
check("the doctor's bar checks pass", bool(ck) and all(c[0] for c in ck[0]) and any("2 Atom" in c[1] for c in ck[0]), ck[:1])
hb = health(1)
check("a style that doesn't load shows in its health", len(hb) > 1 and hb[-1]["failed"] is True and hb[-1]["wanted"] == "nope"
      and hb[-1]["style"] == "islands", hb)
check("and the doctor names it", len(ck) > 1 and any(not c[0] and "'nope' didn't load" in c[1] for c in ck[1]), ck[1:])
kp = re.search(r"kde panel (\d+)", app)
after = re.findall(r"^after (.*)$", app, re.M)
after = json.loads(after[-1]) if after else []
check("an old Atom bar (KDE's panel + Colorizer) on the second screen is converted by ensure()", bool(kp) and len(ens) > 2
      and len(json.loads(ens[2])) == 1 and not any(p[0] == int(kp.group(1)) for p in after)
      and any(p[1] == "com.viviatech.bar" and p[2] == 1 and p[3] == "bottom" and p[4] == 2 for p in after), (ens[2:], after))
th = re.findall(r"^theme (\[.*\]) (.*)$", app, re.M)
laid = json.loads(th[0][0]) if th else []
check("the global theme's layout: one Atom bar at the bottom, KDE's image wallpaper", len(laid) == 1 and laid[0][1] == "com.viviatech.bar"
      and laid[0][3] == "bottom" and laid[0][4] >= 5 and set(th[0][1].split(",")) == {"org.kde.image"}, th)
errs = [l for l in log.splitlines() if ("AtomBar" in l or "com.viviatech.bar" in l) and ("rror" in l or "Cannot" in l)]
check("no QML errors from the bars", not errs, "\n".join(errs[:8]))
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
rm -rf "$t"
exit $rc
