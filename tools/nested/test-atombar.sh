#!/bin/bash
# The Atom Bar's container (plasmoids/com.viviatech.bar, qml/AtomBar; docs/taskbar/LEDGER.md P1.1, P1.6) in a nested
# Plasma at the main screen's size and scale (2560x1440 @1.15), on its wallpaper and palette (the primary screen's
# palette-<connector>.json copied as the virtual screen's, with the bar's colours, and removed after; ATOM_BAR_MATERIAL
# forces its taskbar material): a bottom bar on the Atom container
# in the "islands" style with islands in all three zones (Atom's widgets with the launcher's island as the jewel,
# KDE's own digital clock beside Atom's, the test widget that turns the log on in the centre, another in the stash:
# a stashed widget is kept out of the window), then a second
# bar made by Plasma's scripting on the top edge, then a widget removed by script. Between them: docked under a
# maximized window and by Plasma's Opacity setting, and the Blur material (KWin's blur behind the islands). The bars log their islands under
# Shell.debug ("ATOM bar ID {...}"); the checks read those lines.
#   tools/nested/test-atombar.sh [OUT_DIR]      (copies the log and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
repo=$(cd "$here/../.." && pwd)
state="$HOME/.local/state/rice"
pal="$state/palette-Virtual-0.json"
[ -e "$pal" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
# the palette as the test starts and with the Blur material (the inner script copies them in whole: the live
# displayd may tidy palette-Virtual-0.json away mid-run, as Virtual-0 isn't one of the live screens)
python3 -c "
import json, os, sys; sys.path.insert(0, sys.argv[1])
from atom import bar
p = json.load(open(sys.argv[2])); p['_bar'] = bar.colors(p)
if os.environ.get('ATOM_BAR_MATERIAL'):
    p.setdefault('_materials', {})['taskbar'] = os.environ['ATOM_BAR_MATERIAL']
json.dump(p, open(sys.argv[3] + '/pal-base.json', 'w'))
p.setdefault('_materials', {})['taskbar'] = 'clear'
json.dump(p, open(sys.argv[3] + '/pal-clear.json', 'w'))" "$repo" "$main" "$t"
cp "$t/pal-base.json" "$pal"
trap 'rm -f "$pal"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
layout='{"version":1,"zones":{"start":[{"id":"launcher","items":[2],"props":{"role":"jewel"}},{"id":"pins","items":[3],"props":{}}],"center":[{"id":"b","items":[4],"props":{}}],"end":[{"id":"meters","items":[12,5],"props":{}},{"id":"status","items":[6,7,8],"props":{}},{"id":"clocks","items":[9,10],"props":{}}]},"stash":[11,13]}'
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
plugin=com.viviatech.glimpse

[Containments][1][Applets][3][Configuration][General]
launchers=preferred://filemanager,applications:org.kde.konsole.desktop,applications:zen.desktop,applications:steam.desktop

[Containments][1][Applets][4]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.sysstats

[Containments][1][Applets][12]
immutability=1
plugin=com.viviatech.claudeusage

[Containments][1][Applets][13]
immutability=1
plugin=com.viviatech.shell

[Containments][1][Applets][6]
immutability=1
plugin=com.viviatech.status

[Containments][1][Applets][7]
immutability=1
plugin=com.viviatech.tiling

[Containments][1][Applets][8]
immutability=1
plugin=com.viviatech.session

[Containments][1][Applets][9]
immutability=1
plugin=org.kde.plasma.digitalclock

[Containments][1][Applets][10]
immutability=1
plugin=com.viviatech.clock

[Containments][1][Applets][11]
immutability=1
plugin=com.atom.test.islandb

[Containments][1][General]
AppletOrder=2;3;4;12;5;6;7;8;9;10;11;13
Layout=$layout

[Containments][10]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][10][Wallpaper][org.kde.image][General]
Image=file://$wall
EOF
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=52\n' > "$N/config/plasmashellrc"
cp "$T/pal-base.json" "$PAL"
start_plasma 12
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }
js "desktops().forEach(d => { d.currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General']; d.writeConfig('Image', 'file://$WALL') })" >/dev/null
sleep 4
spectacle -b -n -m -o "$N/out/bar-native.png" >/dev/null 2>&1
mark "loaded"; shot loaded
kw() { python3 -c "import sys; sys.path.insert(0, sys.argv[2]); from atom import kwinscript; print(kwinscript.run(sys.argv[1], answer=True))" "$1" "$REPO"; }
# Clawd's roof (a small plasmashell dock surface over his island), placed from BarContext on this bar
kw 'answer(JSON.stringify(workspace.stackingOrder.filter(w => String(w.resourceClass).includes("plasmashell") && w.dock && w.width < 800 && w.height > 40).map(w => [Math.round(w.x), Math.round(w.y), Math.round(w.width), Math.round(w.height)])))' | sed 's/^/ROOFS /' >> "$N/out/app.log"
# hover: Glimpse's island (one widget: it lights up), then the status island (three: it doesn't), then away
# (fake input moves in KWin's logical coordinates: the screen is 2226 x 1252, the bar its last 52)
mark "hover pins"; $F move 150 1225 wait 200 move 152 1226 wait 900; shot hover
mark "hover status"; $F move 1830 1225 wait 200 move 1832 1226 wait 900
mark "hover away"; $F move 1100 500 wait 200 move 1102 502 wait 900      # (nested: no leave reaches the bar, its hover sticks)
# the test widget's Atom Island opens its panel on the shell's sheet: its island lights as a popup's would
# (unseen notifications: each app's own icon, how many on its corner)
mark "news"; for w in one two three; do notify-send -t 4000 -a ZapZap -i com.rtosta.zapzap "Ana" "$w"; sleep 0.2; done; notify-send -t 4000 -a Discord -i discord "Nuno" "hello"; sleep 2; shot news-toasts; sleep 5; shot news
mark "sheet"; $F move 1113 1226 wait 200 move 1114 1227 wait 300 click wait 1500; shot sheet
mark "sheet closed"; $F move 1113 1226 wait 200 click wait 1500      # (a move first: nested clicks can hit a stale surface)
# the test widget asks for attention (Plasma's NeedsAttentionStatus), then stops
mark "attention"; qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post test '{"attention":true}' >/dev/null; sleep 1.5; shot attention
mark "attention off"; qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post test '{"attention":false}' >/dev/null; sleep 1.5
# fitting (Rice/BarFit.qml's steps): the bar shortened to just what step 3 needs folds Glimpse's pins
narrow=$(python3 -c "
import json, re, sys
r = [json.loads(x) for x in re.findall(r'ATOM bar 1 (\{.*\})', open(sys.argv[1]).read())][-1]
n = r['fitNeeds']; print(int(n[3]) + 2 if len(n) > 3 and n[3] < n[2] else 0)" "$L")
echo "narrow $narrow" >> "$N/out/app.log"
mark "narrow"; js "var p = panelById(1); p.lengthMode = 'custom'; p.minimumLength = $narrow; p.maximumLength = $narrow" >/dev/null; sleep 2.5; shot narrow
mark "wide"; js "panelById(1).lengthMode = 'fill'" >/dev/null; sleep 2.5
# a widget dropped on the bar as the widget explorer drops one (its plugin id as text/x-plasmoidservicename), into
# the gap between Glimpse's island and the centre's: a new island there
qml6 "$REPO/tools/nested/drag-widget.qml" -- com.atom.test.islandc >> "$N/out/app.log" 2>&1 & src=$!
sleep 2
at=$(kw "const w = workspace.windowList().filter(w => w.caption === 'widget source')[0]; answer(w ? Math.round(w.clientGeometry.x + 150) + ' ' + Math.round(w.clientGeometry.y + 150) : 'none')")
echo "source chip at $at" >> "$N/out/app.log"
mark "drop"; $F move $at wait 200 drag $at 600 1226 wait 2500
kill $src
# docked: a touching window must NOT dock; an overflowing window MUST dock; a maximized window MUST dock; then Opacity
maxi() { kw "workspace.windowList().filter(w => w.caption === 'user app').forEach(w => w.setMaximize($1, $1)); answer('max $1')" >> "$N/out/app.log"; }
place_app() { kw "workspace.windowList().filter(w => w.caption === 'user app').forEach(w => { const g = w.frameGeometry; w.frameGeometry = { x: 200, y: $1 - g.height, width: g.width, height: g.height }; }); answer('placed bottom $1')" >> "$N/out/app.log"; }
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
sleep 2
mark "touching"; place_app 1200; sleep 1.5
mark "overflowing"; place_app 1230; sleep 1.5
mark "clear-overflow"; place_app 1050; sleep 1.5
mark "docking"; maxi true; sleep 2; shot docked
mark "undocking"; maxi false; sleep 2; shot freed
mark "opaque"; js 'panelById(1).opacity = "opaque"' >/dev/null; sleep 2; shot opaque
mark "translucent"; js 'panelById(1).opacity = "translucent"' >/dev/null; sleep 1; maxi true; sleep 2
js 'print("opacity " + panelById(1).opacity)' >> "$N/out/app.log"
mark "reset"; js 'panelById(1).opacity = "adaptive"' >/dev/null; sleep 1.5
# the launcher over the maximized window: it minimizes it, and the bar keeps its docked look until it's gone
mark "held"; qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; sleep 2.5; shot launcher
kw "answer('under the launcher, minimized: ' + workspace.windowList().filter(w => w.caption === 'user app').map(w => w.minimized).join(','))" >> "$N/out/app.log"
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; sleep 2
mark "released"; maxi false; kill $app; sleep 1.5
# the Blur material: KWin's blur behind the islands (the palette changes under the running bar)
mark "clear"; cp "$T/pal-clear.json" "$PAL"
sleep 2.5; shot clear
spectacle -b -n -m -o "$N/out/clear-native.png" >/dev/null 2>&1
mark "material back"; cp "$T/pal-base.json" "$PAL"
sleep 2
js 'var p = new Panel("com.viviatech.bar"); p.location = "top"; p.height = 40; p.addWidget("com.atom.test.islandc"); p.addWidget("org.kde.plasma.digitalclock"); print("made " + p.id + " " + p.type + " " + p.location)' >> "$N/out/app.log"
js 'var p = new Panel("com.viviatech.bar"); p.location = "left"; p.height = 48; p.addWidget("com.viviatech.tiling"); p.addWidget("com.atom.test.islandc"); print("made " + p.id + " " + p.type + " " + p.location)' >> "$N/out/app.log"
sleep 4
mark "scripted"; shot scripted
# a layout template's widget order: scripting's Widget.index calls the container's reorderApplets()
mark "reordered"
js 'var p = panels().filter(p => p.type === "com.viviatech.bar" && p.location === "top")[0]; var w = p.widgets("org.kde.plasma.digitalclock")[0]; w.index = 0; print("reordered " + p.id)' >> "$N/out/app.log"
sleep 2
# the Python side (atom/bar.py, `rice.py bar`): a template re-lays the top bar (its widgets reused, a missing one
# added), then config writes pick a style (an unknown one: the bar falls back to islands) and its options, then back;
# the running container takes each live (scripting writes keys of its main.xml)
top=$(js 'print(panels().filter(p => p.type === "com.viviatech.bar" && p.location === "top")[0].id)')
py() { python3 -c "import sys, json; sys.path.insert(0, sys.argv[1]); from atom import bar, util; $1" "$REPO" "${@:2}"; }
mark "templated"
js "$(py 'print(bar.layout_script(json.loads(sys.argv[3]), bar_id=int(sys.argv[2])))' "$top" '{"zones": {"start": [{"id": "tc", "widgets": ["com.atom.test.islandc"], "props": {"role": "jewel"}}], "end": [{"id": "clk", "widgets": ["org.kde.plasma.digitalclock", "com.atom.test.islandb"]}]}, "stash": []}')" | sed 's/^/templated /' >> "$N/out/app.log"
sleep 2.5
mark "styled"
js "$(py 'print(util.script("atombar-config", container=bar.CONTAINER, ids=[int(sys.argv[2])], values={"Style": "nope", "StyleOptions": json.dumps({"probe": 1})}))' "$top")" | sed 's/^/styled /' >> "$N/out/app.log"
sleep 2
mark "styled back"
js "$(py 'print(util.script("atombar-config", container=bar.CONTAINER, ids=[int(sys.argv[2])], values={"Style": "islands", "StyleOptions": ""}))' "$top")" >/dev/null
sleep 2
# Plasma's window settings through the bar's bridge (qml/AtomBar/PanelBridge.qml), as Bus commands: three posted in a
# moment go out in one or two scripts (one queue); a key Plasma doesn't have is refused; then KDE's side changes one
# (scripting) and the bar reads it; then everything back
post() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post atombar "$1" >/dev/null; }
mark "bridge"
post '{"bar":1,"op":"set","values":{"location":"top"}}' & p1=$!
post '{"bar":1,"op":"set","values":{"thickness":44}}' & p2=$!
post '{"bar":1,"op":"set","values":{"opacity":"translucent","colour":"red","focusShortcut":"Meta+Alt+B"}}' & p3=$!
wait $p1 $p2 $p3          # (not a bare wait: plasmashell is a job of this shell too)
sleep 3; shot bridge
mark "bridge read"; js 'panelById(1).hiding = "dodgewindows"; print("hiding set")' >> "$N/out/app.log"; sleep 1.5
mark "bridge back"
post '{"bar":1,"op":"set","values":{"location":"bottom","thickness":52,"opacity":"adaptive","hiding":"none","focusShortcut":""}}'
sleep 3
js 'print(panels().map(p => p.id + ":" + p.type + "@" + p.location + "=" + p.widgetIds.length).join(" "))' >> "$N/out/app.log"
js 'panelById(1).widgets().filter(w => w.type === "com.atom.test.islanda").forEach(w => w.remove()); print("removed")' >> "$N/out/app.log"
sleep 3
mark "removed"; shot removed
stop_plasma
cp "$N/config/plasma-org.kde.plasma.desktop-appletsrc" "$N/out/appletsrc.after"
I
chmod +x "$t/inner.sh"
N=$(WALL="$wall" PAL="$pal" T="$t" ATOM_NESTED_W=2560 ATOM_NESTED_H=1440 ATOM_NESTED_SCALE=1.15 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 200 | tail -1)
L="$N/out/plasmashell.log"
python3 - "$N" "$t" <<'PY'
import json, re, sys
N = sys.argv[1]
log = open(f"{N}/out/plasmashell.log", errors="replace").read()
app = open(f"{N}/out/app.log", errors="replace").read() if __import__("os").path.exists(f"{N}/out/app.log") else ""
def phase(name):        # the text between a mark and the next one
    m = re.split(r"qml: ATOM ## ", log)
    return next((x for x in m if x.startswith(name)), "")
def last(text, bar):
    found = [json.loads(x) for x in re.findall(r"ATOM bar %s (\{.*\})" % bar, text)]
    return found[-1] if found else None
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)) if info and not ok else ""))
    fail |= not ok
b = last(log.split("ATOM ## hover pins")[0], 1)
check("the bottom bar laid out", b is not None)
if b:
    isl = {i["id"]: i for i in b["islands"]}
    plug = lambda i: [x[1] for x in isl[i]["items"]]
    check("no Plasma background", b["background"] == 0, b["background"])
    check("horizontal, 52 thick", b["horizontal"] and b["thickness"] == 52, b)
    check("the islands style loaded", b["style"] == "islands", b["style"])
    check("on its screen's bottom edge", b["screen"] == "Virtual-0" and abs(b["origin"][1] + 52 - 1252) <= 2, b["origin"])
    check("start island at the start", isl["launcher"]["pos"] == 0 and isl["launcher"]["len"] > 0, isl["launcher"])
    check("widgets sit in the stash (a test widget, the shell host)", b["stash"] == [11, 13], b["stash"])
    check("end island ends at the bar's end", abs(isl["clocks"]["pos"] + isl["clocks"]["len"] - b["length"]) <= 1, isl["clocks"])
    mid = isl["b"]["pos"] + isl["b"]["len"] / 2
    check("centre island centred", abs(mid - b["length"] / 2) <= 1, isl["b"])
    check("KDE's clock and Atom's in one island", plug("clocks") == ["org.kde.plasma.digitalclock", "com.viviatech.clock"], plug("clocks"))
    status = [x[2] for x in isl["status"]["items"]]
    check("widgets of one island 6 px apart", len(status) == 3 and all(abs(status[i + 1] - (isl["status"]["items"][i][2] + isl["status"]["items"][i][4]) - 6) <= 1 for i in range(2)), isl["status"]["items"])
    check("islands 16 px apart", abs(isl["status"]["pos"] - (isl["meters"]["pos"] + isl["meters"]["len"]) - 16) <= 1, (isl["meters"], isl["status"]))
    band = [(x[1], x[3], x[5]) for i in isl.values() for x in i["items"]]
    check("widgets fill the bar's full height (y 0, 52 high, same free and docked)", all(abs(y) <= 1 and abs(h - 52) <= 1 for _, y, h in band), band)
    check("Glimpse's pins have room", isl["pins"]["len"] >= 4 * 30, isl["pins"])
    check("nothing hovered, open or calling at rest", all(not i["states"] for i in isl.values()), {k: i["states"] for k, i in isl.items()})
    sizes = [x[4] for x in isl["clocks"]["items"]]
    check("every widget got a size", all(w > 0 for w in sizes), sizes)
def reports(ph, bar=1):
    return [json.loads(x) for x in re.findall(r"ATOM bar %s (\{.*\})" % bar, phase(ph))]
tc = reports("touching")
ov = reports("overflowing")
co = reports("clear-overflow")
check("a window merely touching the bar does NOT dock it", not tc or all(r["docked"] is False for r in tc), [r.get("docked") for r in tc])
check("a window overflowing under the bar DOES dock it", bool(ov) and ov[-1]["docked"] is True and ov[-1].get("overflowing") is True, [(r.get("docked"), r.get("overflowing")) for r in ov])
check("moving the window clear of the bar frees it again", bool(co) and co[-1]["docked"] is False, [r.get("docked") for r in co])
d = reports("docking")
check("a maximized window docks the bar", bool(d) and d[-1]["docked"] is True, [r.get("docked") for r in d])
if d:
    band = [(x[1], x[3], x[5]) for i in d[-1]["islands"] for x in i["items"]]
    check("docked, widgets keep the exact same height (y 0, 52 high)", all(abs(y) <= 1 and abs(h - 52) <= 1 for _, y, h in band), band)
u = reports("undocking")
check("unmaximized, the bar is free again", bool(u) and u[-1]["docked"] is False, [r.get("docked") for r in u])
o = reports("opaque")
check("Opacity Opaque: always docked", bool(o) and o[-1]["docked"] is True, [r.get("docked") for r in o])
t = reports("translucent")
check("Opacity Translucent: never docked, even under a maximized window", bool(t) and all(r["docked"] is False for r in t)
      and "max true" in app, [r.get("docked") for r in t])
rm = re.search(r"ROOFS (\[.*\])", app)
roofs = json.loads(rm.group(1)) if rm else []
if b:
    mt = next(x for x in b["islands"] if x["id"] == "meters")
    check("Clawd's roof stands on his island, on the screen's bottom edge", len(roofs) == 1 and abs(roofs[0][1] + roofs[0][3] - 1252) <= 1
          and roofs[0][2] >= 150 and roofs[0][0] <= mt["pos"] + mt["len"] and roofs[0][0] + roofs[0][2] >= mt["pos"], (roofs, mt["pos"], mt["len"]))
nw = int((re.search(r"narrow (\d+)", app) or [0, 0])[1])
na, wi = reports("narrow"), reports("wide")
check("a bar short of room folds Glimpse's pins (fit step 3)", nw > 0 and bool(na) and na[-1]["fitStep"] == 3
      and abs(na[-1]["length"] - nw) <= 2, (nw, [(r["length"], r["fitStep"]) for r in na]))
if na and b:
    pn = lambda r: next(x["len"] for x in r["islands"] if x["id"] == "pins")
    ends = max(x["pos"] + x["len"] for x in na[-1]["islands"])
    check("short of room, the pins give way and every island stays on the bar", pn(na[-1]) < pn(b) and ends <= na[-1]["length"] + 1,
          (pn(b), pn(na[-1]), ends, na[-1]["length"]))
if na and b:
    check("in the screen's corners the end islands are corner notches, not on a shorter bar",
          [(x["id"], x["corner"]) for x in b["islands"] if x["corner"]] == [("launcher", "s"), ("clocks", "e")]
          and not any(x["corner"] for x in na[-1]["islands"]), ([(x["id"], x["corner"]) for x in b["islands"]], [x["corner"] for x in na[-1]["islands"]]))
check("the islands glide to their new places (springs, not jumps)", bool(na) and na[-1]["glideFrames"] >= 8, [r.get("glideFrames") for r in na])
check("full length again, nothing given up", bool(wi) and wi[-1]["fitStep"] == 0, [(r["length"], r["fitStep"]) for r in wi])
dr = reports("drop")
if dr:
    ids = [x["id"] for x in dr[-1]["islands"]]
    newi = [x for x in dr[-1]["islands"] if x["id"] not in ("launcher", "pins", "b", "meters", "status", "clocks")]
    check("a widget dropped in a gap makes a new island there", len(newi) == 1 and newi[0]["zone"] == "start" and ids.index(newi[0]["id"]) == 2
          and [x[1] for x in newi[0]["items"]] == ["com.atom.test.islandc"], (ids, newi, re.findall(r"source chip at [^\n]*|drag finished \S+", app + log)))
else:
    check("a widget dropped in a gap makes a new island there", False, re.findall(r"source chip at [^\n]*|drag finished \S+", app + log))
def st(r, i):
    return next((x["states"] for x in r["islands"] if x["id"] == i), None)
hp, hs, ha = reports("hover pins"), reports("hover status"), reports("hover away")
so, sc = reports("sheet"), [r for r in [last(log.split("ATOM ## attention")[0], 1)] if r]
check("an Atom sheet open lights its widget's island", bool(so) and "e" in st(so[-1], "b") and 'shell kind "demo"' in log,
      [st(r, "b") for r in so])
check("closed, the island lets go", bool(sc) and "e" not in st(sc[-1], "b"), [st(r, "b") for r in sc])
at, ao = reports("attention"), reports("attention off")
check("a widget asking for attention marks its island", bool(at) and "a" in st(at[-1], "b"), [st(r, "b") for r in at])
check("and stops", bool(ao) and "a" not in st(ao[-1], "b"), [st(r, "b") for r in ao])
check("hovering a widget's island marks it", bool(hp) and "h" in st(hp[-1], "pins"), [st(r, "pins") for r in hp])
check("hovering moves on (the status island marked, pins not)", bool(hs) and "h" in st(hs[-1], "status") and not st(hs[-1], "pins"),
      [(st(r, "pins"), st(r, "status")) for r in hs])
h = reports("held")
check("under the launcher the bar holds its docked look", "minimized: true" in app and any(r["held"] for r in h)
      and all(r["docked"] for r in h), ([(r["docked"], r["held"]) for r in h], re.findall(r"minimized: \S*", app)))
# (the last report before the material goes back: when the palette's own material is Blur already, nothing
# changes in the phase and the bar logs nothing new)
c = [r for r in [last(log.split("ATOM ## material back")[0], 1)] if r]
check("the Blur material blurs behind every island", bool(c) and c[-1]["blur"] == len(c[-1]["islands"]) and c[-1]["blur"] >= 5,
      [(r["blur"], len(r["islands"])) for r in c])
base_mat = json.load(open(f"{sys.argv[2]}/pal-base.json")).get("_materials", {}).get("taskbar", "solid")
want_dock_blur = 1 if base_mat in ("clear", "matte") else 0
check("docked, KWin blur follows the chosen material", bool(d) and d[-1]["blur"] == want_dock_blur, (base_mat, [r.get("blur") for r in d]))
s = last(log, 11) or next((last(log, i) for i in range(2, 40) if i not in (1, 10) and last(log, i)), None)
made = re.search(r"made (\d+) (\S+) (top)", app)
check("scripting made a bar on the Atom container", bool(made) and made.group(2) == "com.viviatech.bar" and made.group(3) == "top", app[:300])
if made:
    s = last(log.split("ATOM ## reordered")[0], made.group(1))
    check("its widgets landed in it", s is not None and sum(len(i["items"]) for i in s["islands"]) == 2, s)
    ro = last(phase("reordered"), made.group(1))
    check("scripting's Widget.index reorders the widgets", ro is not None
          and [x[1] for i in ro["islands"] for x in i["items"]] == ["org.kde.plasma.digitalclock", "com.atom.test.islandc"],
          (ro, re.findall(r"reordered \S+", app)))
    tp = last(phase("templated"), made.group(1))
    check("a template from atom/bar.py re-lays the running bar (widgets reused, a missing one added)", tp is not None
          and [(i["id"], [x[1] for x in i["items"]]) for i in tp["islands"]]
          == [("tc", ["com.atom.test.islandc"]), ("clk", ["org.kde.plasma.digitalclock", "com.atom.test.islandb"])],
          (tp and [(i["id"], [x[1] for x in i["items"]]) for i in tp["islands"]], re.findall(r"templated .*", app)))
    sy, sb = last(phase("styled"), made.group(1)), last(phase("styled back"), made.group(1))
    check("a Style and StyleOptions written by script reach the running bar (an unknown style: islands)",
          'the style "nope" didn\'t load' in phase("styled") and sy is not None and sy["style"] == "islands"
          and sy["options"] == {"probe": 1}, (sy and sy["options"], re.findall(r"styled .*", app)))
    check("and back", sb is not None and sb["options"] == {} and sb["style"] == "islands", sb and (sb["style"], sb["options"]))
br, brr, brb = reports("bridge"), reports("bridge read"), reports("bridge back")
writes = re.findall(r"ATOM bar 1 wrote (\S+) (\{.*\})", phase("bridge"))
pb = br[-1].get("panel") if br else None
# (15: KWin puts it under the window strip along the top edge)
check("the bridge writes Plasma's settings in one queue", 1 <= len(writes) <= 2 and all(w[0] == "ok" for w in writes)
      and bool(pb) and pb["location"] == "top" and pb["thickness"] == 44 and pb["opacity"] == "translucent"
      and br[-1]["origin"][1] == 15 and br[-1]["thickness"] == 44, (writes, pb, br[-1]["origin"] if br else None))
check("a key Plasma doesn't have is refused", "can't set colour" in phase("bridge"), "")
check("the focus shortcut is the bar's own", bool(pb) and pb["focusShortcut"] == "Meta+Alt+B", pb and pb["focusShortcut"])
check("the bar reads what KDE's side changed", bool(brr) and brr[-1]["panel"]["hiding"] == "dodgewindows",
      [r["panel"]["hiding"] for r in brr])
pk = brb[-1]["panel"] if brb else None
check("and everything goes back", bool(pk) and pk["location"] == "bottom" and pk["thickness"] == 52 and pk["hiding"] == "none"
      and pk["opacity"] == "adaptive" and pk["focusShortcut"] == "" and brb[-1]["origin"][1] == 1200, pk)
vm = re.search(r"made (\d+) (\S+) (left)", app)
v = last(log, vm.group(1)) if vm else None
if v:
    vit = [x for i in v["islands"] for x in i["items"]]
    check("a vertical bar lays its widgets down its length, across its band", not v["horizontal"] and len(vit) == 2
          and all(abs(x[2]) <= 1 and abs(x[4] - v["thickness"]) <= 1 and x[5] > 0 for x in vit) and vit[1][3] > vit[0][3],
          (v["thickness"], vit))
else:
    check("a vertical bar lays its widgets down its length, across its band", False, app[-400:])
r = last(log, 1)
check("a removed widget leaves its island", r is not None and "b" not in [i["id"] for i in r["islands"]] and "removed" in app, r)
after = open(f"{N}/out/appletsrc.after").read() if __import__("os").path.exists(f"{N}/out/appletsrc.after") else ""
m = re.search(r"\[Containments\]\[1\]\[General\][^\[]*AppletOrder=([^\n]*)\n(?:[^\[]*\n)?Layout=([^\n]*)", after)
check("the layout and KDE's order saved", bool(m) and m.group(1) == "2;3;15;12;5;6;7;8;9;10;11;13" and '"clocks"' in m.group(2), m.group(0) if m else after[-600:])
errs = [l for l in log.splitlines() if ("AtomBar" in l or "com.viviatech.bar" in l or "com.viviatech.shell" in l or "Rice/Bar" in l)
        and ("rror" in l or "TypeError" in l or "ReferenceError" in l or "Cannot" in l)]
check("no QML errors from the bar, its context or the stashed shell host", not errs, "\n".join(errs[:8]))
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
exit $rc
