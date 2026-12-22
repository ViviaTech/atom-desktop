#!/bin/bash
# Atom's taskbar editor (qml/AtomBar/Editor.qml + editor/; docs/taskbar/LEDGER.md P4) in a nested Plasma at the main
# screen's size and scale (2560x1440 @1.15) on its wallpaper and palette: a bottom Atom bar with six islands and a
# window open, then the editor opened by `rice.py bar edit` (the window goes, the room comes in), the keys walking the
# bar, a widget grabbed and moved and the move undone, a widget removed (Delete) and undone and removed again, an
# island dragged by its tag, a widget dragged off the bar, a widget brought in from the Widgets shelf with the keys,
# the bar's own edge dragged for its size and its end for its length (both undone), the deck's tabs, and Done: the window comes back and the removed widget leaves for good (Plasma's own "remove").
# The editor logs its state under Shell.debug ("ATOM editor {...}"), the bar its islands ("ATOM bar 1 {...}").
#   tools/nested/test-atombar-editor.sh [OUT_DIR]      (copies the log and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
repo=$(cd "$here/../.." && pwd)
state="$HOME/.local/state/rice"
pal="$state/palette-Virtual-0.json"
[ -e "$pal" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
python3 -c "
import json, sys; sys.path.insert(0, sys.argv[1])
from atom import bar
p = json.load(open(sys.argv[2])); p['_bar'] = bar.colors(p)
json.dump(p, open(sys.argv[3] + '/pal-base.json', 'w'))" "$repo" "$main" "$t"
cp "$t/pal-base.json" "$pal"
trap 'rm -f "$pal"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
layout='{"version":1,"zones":{"start":[{"id":"launcher","items":[2],"props":{"role":"jewel"}},{"id":"pins","items":[3],"props":{}}],"center":[{"id":"b","items":[4],"props":{}}],"end":[{"id":"meters","items":[5],"props":{}},{"id":"status","items":[6,7,8],"props":{}},{"id":"clocks","items":[9,10],"props":{}}]},"stash":[]}'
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
launchers=preferred://filemanager,applications:org.kde.konsole.desktop

[Containments][1][Applets][4]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.sysstats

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

[Containments][1][General]
AppletOrder=2;3;4;5;6;7;8;9;10
Layout=$layout

[Containments][20]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][20][Wallpaper][org.kde.image][General]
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
kw() { python3 -c "import sys; sys.path.insert(0, sys.argv[2]); from atom import kwinscript; print(kwinscript.run(sys.argv[1], answer=True))" "$1" "$REPO"; }
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
sleep 4
mark "loaded"; shot loaded
# the widgets unlocked (an editor on a locked bar refuses), as Plasma's "Unlock Widgets"
js 'locked = false; print("unlocked " + !locked)' >> "$N/out/app.log"
sleep 1
K() { $F "$@" wait 350; }          # keys with time for the views to follow
# (the Linux key codes: Up 103, Down 108, Left 105, Right 106, Enter 28, Esc 1, Tab 15, Delete 111, Z 44, Ctrl 29)
mark "open"; python3 "$REPO/rice.py" bar edit >> "$N/out/app.log" 2>&1; sleep 2.5; shot open
spectacle -b -n -m -o "$N/out/open-native.png" >/dev/null 2>&1
kw "answer('editing, minimized: ' + workspace.windowList().filter(w => w.caption === 'user app').map(w => w.minimized).join(','))" >> "$N/out/app.log"
mark "walk"; K key 106 key 106                       # launcher -> Glimpse -> the test widget
mark "grab"; K key 105 key 28 key 106 key 106; shot holding    # back to Glimpse, grab it, two steps on
mark "dropped"; K key 28
mark "undo"; K keydown 29 key 44 keyup 29
mark "redo"; K keydown 29 keydown 42 key 44 keyup 42 keyup 29
mark "undo again"; K keydown 29 key 44 keyup 29
# KDE's clock (the 7th widget) removed with Delete, undone, removed again: it leaves at Done
mark "to clock"; K key 106 key 106 key 106 key 106 key 106    # (from Glimpse: test, sysstats, status, tiling, session, clock)
K key 106
mark "removed"; K key 111
mark "remove undone"; K keydown 29 key 44 keyup 29
mark "removed again"; K key 111; shot removed
# an island dragged by its tag (Glimpse's pins, to the end zone), then undone
report() { grep -o "ATOM bar 1 {.*}" "$L" | tail -1 | sed 's/^ATOM bar 1 //'; }
pins=$(report | python3 -c "import json, sys; r = json.load(sys.stdin); i = next(x for x in r['islands'] if x['id'] == 'pins'); print(round(i['pos'] + i['len'] / 2))")
echo "pins tag at $pins" >> "$N/out/app.log"
mark "tag drag"; $F move "$pins" 1172 wait 200 move $((pins + 1)) 1172 wait 200 drag $((pins + 1)) 1172 1500 1172 wait 1200; shot tagdrag
mark "tag undone"; K keydown 29 key 44 keyup 29
# a widget dragged off the bar (the tiling button: far up into the room), then undone
tiling=$(report | python3 -c "import json, sys; r = json.load(sys.stdin); x = next(x for i in r['islands'] for x in i['items'] if x[1] == 'com.viviatech.tiling'); print(round(x[2] + x[4] / 2))")
echo "tiling at $tiling" >> "$N/out/app.log"
mark "drag off"; $F move "$tiling" 1226 wait 200 move $((tiling + 1)) 1226 wait 200 drag $((tiling + 1)) 1226 $((tiling + 1)) 800 wait 1200
mark "drag off undone"; K keydown 29 key 44 keyup 29
# the bar's own edges: its inner one up 20 px, then its end 500 px in; both undone
mark "edge hover"; $F move 1000 1190 wait 200 move 1001 1198 wait 500; shot edgehover
mark "edge drag"; $F move 1000 1198 wait 200 press glide 1000 1198 1000 1178 400 wait 1600 release & sleep 1.2; shot edgedrag; wait $!; sleep 1.2; shot edgedone
mark "edge undone"; K keydown 29 key 44 keyup 29; sleep 1.2
mark "end drag"; $F move 2221 1226 wait 200 move 2222 1226 wait 300 press glide 2222 1226 1722 1226 400 wait 1600 release & sleep 1.7; shot enddrag; wait $!; sleep 1.2; shot enddone
mark "end undone"; K keydown 29 key 44 keyup 29; sleep 1.2
# a widget brought in from the shelf with the keys: up to the launcher's island, up again to the shelf, down to
# the test widget C, Enter brings it (held where the focus was), Enter drops it
idx=$(grep -o "ATOM editor catalog \[.*\]" "$L" | tail -1 | sed 's/^ATOM editor catalog //' | python3 -c "import json, sys; print(json.load(sys.stdin).index('com.atom.test.islandc'))" 2>/dev/null || echo -1)
echo "islandc at shelf row $idx" >> "$N/out/app.log"
mark "to shelf"; K key 105 key 105 key 105 key 105 key 105 key 105 key 105 key 105 key 103 key 103
if [ "$idx" -ge 0 ]; then for _ in $(seq 1 "$idx"); do $F key 108 wait 60; done; fi
sleep 0.5
mark "bring"; K key 28; sleep 1.5; shot bringing
mark "brought"; K key 28
# the deck's tabs (Tab: Style, Bar, the selection)
mark "tab style"; K key 15
mark "tab bar"; K key 15; shot deck-bar
mark "tab back"; K key 1
# a style from the deck: three rows down is Full (after Islands, Bubbles and Drawer; the bar tries each on), Enter picks it with
# its window settings, one undo takes both back
mark "to styles"; K key 15 key 15; sleep 0.3; for _ in 1 2 3; do K key 108; done; sleep 1; shot style-tried
mark "style picked"; K key 28; sleep 1.5; shot style-picked
mark "style undone"; K keydown 29 key 44 keyup 29; sleep 1.5; K key 1
# Done (Esc from the bench): the window comes back, the clock leaves for good
mark "done"; K key 1; sleep 2; shot done
kw "answer('after, minimized: ' + workspace.windowList().filter(w => w.caption === 'user app').map(w => w.minimized).join(','))" >> "$N/out/app.log"
js 'print("widgets after " + panelById(1).widgets().map(w => w.type).join(","))' >> "$N/out/app.log"
# Plasma's edit mode opens the editor too (the bar's "Edit Taskbar…" and edit mode are one door)
mark "edit mode"; python3 -c "import dbus; dbus.Interface(dbus.SessionBus().get_object('org.kde.plasmashell', '/PlasmaShell'), 'org.freedesktop.DBus.Properties').Set('org.kde.PlasmaShell', 'editMode', dbus.Boolean(True))" >> "$N/out/app.log" 2>&1; sleep 2
$F move 1100 1226 wait 200 move 1101 1227 wait 300 click wait 2500       # a click on the bar in edit mode
echo "edit mode after the click: $(qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.editMode)" >> "$N/out/app.log"
mark "edit mode done"; K key 1; sleep 2
kill $app
stop_plasma
cp "$N/config/plasma-org.kde.plasma.desktop-appletsrc" "$N/out/appletsrc.after"
I
chmod +x "$t/inner.sh"
N=$(WALL="$wall" PAL="$pal" T="$t" ATOM_NESTED_W=2560 ATOM_NESTED_H=1440 ATOM_NESTED_SCALE=1.15 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 200 | tail -1)
python3 - "$N" <<'PY'
import json, os, re, sys
N = sys.argv[1]
log = open(f"{N}/out/plasmashell.log", errors="replace").read()
app = open(f"{N}/out/app.log", errors="replace").read() if os.path.exists(f"{N}/out/app.log") else ""
def phase(name):
    return next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(name + " ")), "")
def eds(ph):
    return [json.loads(x) for x in re.findall(r"ATOM editor (\{.*\})", phase(ph))]
def bars(ph):
    return [json.loads(x) for x in re.findall(r"ATOM bar 1 (\{.*\})", phase(ph))]
def ed(ph):
    e = eds(ph)
    return e[-1] if e else None
def bar(ph):
    b = bars(ph)
    return b[-1] if b else None
def order(b):
    return [(i["id"], [x[1].split(".")[-1] for x in i["items"]]) for i in b["islands"]] if b else None
def zone_of(b, iid):
    return next((i["zone"] for i in b["islands"] if i["id"] == iid), None) if b else None
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)) if info and not ok else ""))
    fail |= not ok
b0 = bar("loaded") or next((json.loads(x) for x in reversed(re.findall(r"ATOM bar 1 (\{.*\})", log.split("ATOM ## open")[0]))), None)
check("the bar laid out its six islands", b0 is not None and len(b0["islands"]) == 6, order(b0))
o = eds("open")
oe = o[-1] if o else None
check("`rice.py bar edit` opens the editor on the bar", "ATOM editor open 1 Virtual-0" in phase("open") and oe is not None and oe["wanted"],
      (re.findall(r"ATOM editor open.*", log)[:2], app[-300:]))
if oe:
    check("it opened all the way", any(e["progress"] == 1 for e in o), [e["progress"] for e in o])
    check("the room leaves the bar's strip open", abs(oe["strip"][1] - 1200) <= 2 and abs(oe["strip"][3] - 52) <= 2, oe["strip"])
    check("a tag for every island, a card for the screen", oe["tags"] == 6 and oe["cards"] == 1, (oe["tags"], oe["cards"]))
    check("the Widgets shelf has the catalog", oe["shelf"] >= 10, oe["shelf"])
    check("the deck shows the Style tab", oe["tab"] == "style" and oe["deck"] > 0, (oe["tab"], oe["deck"]))
    check("the focus starts on the bar's first widget", oe["zone"] == "bench" and oe["item"] == 2, (oe["zone"], oe["item"]))
check("the screen's window steps back", "editing, minimized: true" in app, re.findall(r"editing, minimized: \S*", app))
w = ed("walk")
check("the arrows walk the bar's widgets", w is not None and w["item"] == 4 and w["input"] == "keys", w and (w["item"], w["input"]))
g = ed("grab")
check("Enter grabs a widget, the arrows move it", g is not None and g["held"] and g["held"]["id"] == 3 and g["held"]["kind"] == "item",
      g and g["held"])
d, d0 = bar("dropped"), b0
check("dropped, Glimpse sits elsewhere", d is not None and order(d) != order(d0) and "glimpse" in str(order(d)), (order(d0), order(d)))
du = ed("dropped")
check("the move is in the history", du is not None and du["undo"] >= 1 and du["held"] is None, du and (du["undo"], du["held"]))
u = bar("undo")
check("Ctrl+Z puts it back", u is not None and order(u) == order(d0), order(u))
r = bar("redo")
check("Ctrl+Shift+Z does it again", r is not None and order(r) == order(d), order(r))
ua = bar("undo again")
check("and undo again", ua is not None and order(ua) == order(d0), order(ua))
rm = bar("removed")
ce = ed("to clock")
check("the focus reached KDE's clock", ce is not None and ce["item"] == 9 or (ed("removed") or {}).get("undo", 0) > 0, ce and ce["item"])
check("Delete puts a widget away (the stash)", rm is not None and 9 in rm["stash"] and "digitalclock" not in str(order(rm)), rm and (rm["stash"], order(rm)))
ru = bar("remove undone")
check("undone, it's back in its island", ru is not None and 9 not in ru["stash"] and "digitalclock" in str(order(ru)), ru and (ru["stash"], order(ru)))
ra = bar("removed again")
check("removed again", ra is not None and 9 in ra["stash"], ra and ra["stash"])
td = bar("tag drag")
check("an island dragged by its tag moves to the end", td is not None and zone_of(td, "pins") == "end",
      (order(td), re.findall(r"pins tag at \S+", app)))
tu = bar("tag undone")
check("and back", tu is not None and zone_of(tu, "pins") == "start", order(tu))
do = bar("drag off")
check("a widget dragged far off the bar leaves it", do is not None and 7 in do["stash"], (do and do["stash"], re.findall(r"tiling at \S+", app)))
dou = bar("drag off undone")
check("and comes back", dou is not None and 7 not in dou["stash"], dou and dou["stash"])
win = lambda ph: (ed(ph) or {}).get("window") or {}
check("the pointer on the bar's inner edge finds it", (ed("edge hover") or {}).get("edge") == "inner", ed("edge hover"))
ghosts = [e["sizing"]["label"] for e in eds("edge drag") if e.get("sizing")]
check("dragged up 20 px, the bar is 20 px thicker", win("edge drag").get("thickness") == 72, (win("edge drag"), ghosts[-3:]))
check("Ctrl+Z gives its size back", win("edge undone").get("thickness") == 52, win("edge undone"))
we = win("end drag")
check("its end dragged in 500 px, the bar is that much shorter, from the left", we.get("lengthMode") == "custom"
      and we.get("alignment") == "left" and abs(we.get("length", 0) - 1726) <= 6, we)
check("Ctrl+Z fills the edge again", win("end undone").get("lengthMode") == "fill" and win("end undone").get("length", 0) >= 2225,
      win("end undone"))
sh = ed("to shelf")
check("Up from the bar's start reaches the Widgets shelf", sh is not None and sh["zone"] == "widgets", sh and sh["zone"])
idx = int((re.search(r"islandc at shelf row (-?\d+)", app) or [0, -1])[1])
br, bt = bar("brought"), ed("bring")
check("the catalog lists the test widget", idx >= 0, app[-200:])
check("Enter on a shelf widget brings it to the bar, held", bt is not None and bt["held"] is not None and bt["held"]["fresh"],
      (bt and bt["held"], re.findall(r"ATOM editor bring.*", log)))
check("dropped, it has an island of its own", br is not None and any(x[1] == "com.atom.test.islandc" for i in br["islands"] for x in i["items"]),
      order(br))
ts, tb = ed("tab style"), ed("tab bar")
check("Tab walks the deck's tabs", ts is not None and tb is not None and ts["zone"] == "deck" and tb["tab"] != ts["tab"] and tb["deck"] > 0,
      (ts and ts["tab"], tb and tb["tab"]))
tr, sp, su = ed("to styles"), bar("style picked"), bar("style undone")
check("the bar tries the focused style on", tr is not None and tr["tab"] == "style" and bool(tr["override"]), tr and (tr["tab"], tr["row"], tr["override"]))
check("Enter picks it, with its window settings", sp is not None and sp["style"] == tr["override"] != "islands"
      and (sp["style"] != "full" or sp["panel"]["opacity"] == "opaque"), sp and (sp["style"], sp["panel"]))
check("Ctrl+Z takes both back", su is not None and su["style"] == "islands" and su["panel"]["opacity"] == "adaptive"
      and su["panel"]["hiding"] == "none", su and (su["style"], su["panel"]))
dn = phase("done")
gone = re.search(r"ATOM editor done 1 (\{.*\})", log)
check("Done ends the session, the put-away widget leaves for good", gone is not None and 9 in json.loads(gone.group(1))["removed"], gone and gone.group(0))
check("the window comes back", "after, minimized: false" in app, re.findall(r"after, minimized: \S*", app))
wa = (re.search(r"widgets after (\S*)", app) or [None, ""])[1]
check("Plasma removed KDE's clock; the brought widget stays", "org.kde.plasma.digitalclock" not in wa and "com.atom.test.islandc" in wa, wa)
em = phase("edit mode")
check("a click on the bar in Plasma's edit mode opens the editor (and ends the edit mode)", "ATOM editor open 1" in em
      and "edit mode after the click: false" in app, (em[:200], re.findall(r"edit mode after.*", app)))
after = open(f"{N}/out/appletsrc.after").read() if os.path.exists(f"{N}/out/appletsrc.after") else ""
check("the clock's config is gone from the appletsrc", "plugin=org.kde.plasma.digitalclock" not in after, "")
errs = [l for l in log.splitlines() if ("AtomBar" in l or "com.viviatech.bar" in l)
        and ("rror" in l or "TypeError" in l or "ReferenceError" in l or "Cannot" in l or "is not a function" in l)]
check("no QML errors from the bar or the editor", not errs, "\n".join(errs[:10]))
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
exit $rc
