#!/bin/bash
# Bar buttons (plasmoids/com.viviatech.button, atom/buttons.py) in a nested Plasma: a bar with a button of the test's own
# (a BarButton that says what happens to it), the clipboard's, one that turns a module on, the room's lights (there only
# where lights answer) and one nobody declares; pressed, wheeled and middle-clicked, then one brought in from the
# editor's shelf. Commands are only logged (Shell.debug).
#   tools/nested/test-bar-buttons.sh [OUT_DIR]      (copies the log and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
repo=$(cd "$here/../.." && pwd)
pal="$HOME/.local/state/rice/palette-Virtual-0.json"
[ -e "$pal" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
cat > "$t/Live.qml" <<'EOF'
import QtQuick
import Atom
BarButton {
    id: b
    property int notches: 0
    label: "Test button"
    tip: "Wheeled " + b.notches
    lit: b.notches > 0
    news: b.notches > 1
    onClicked: console.warn("ATOM test clicked on", b.screenName, "dry", b.dry)
    onMiddleClicked: console.warn("ATOM test middle")
    onScrolled: n => { b.notches += n; console.warn("ATOM test scrolled", b.notches) }
}
EOF
python3 - "$repo" "$main" "$t" <<'EOF'
import json, sys
sys.path.insert(0, sys.argv[1])
from atom import bar, buttons
p = json.load(open(sys.argv[2]))
p["_bar"] = bar.colors(p)
plain = {"module": "", "desc": "", "panel": "", "run": [], "toggle": False, "qml": "", "default": True}
p["_buttons"] = buttons.every() + [
    {**plain, "key": "test/live", "label": "Mine", "icon": "bolt", "qml": f"file://{sys.argv[3]}/Live.qml"},
    {**plain, "key": "test/switch", "label": "A switch", "icon": "toggle_on", "module": "nobody", "toggle": True, "default": False}]
json.dump(p, open(sys.argv[3] + "/pal-base.json", "w"))
EOF
cp "$t/pal-base.json" "$pal"
trap 'rm -f "$pal"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
applet() { printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' "$1" "$2"; [ -n "${3:-}" ] && printf '[Containments][1][Applets][%s][Configuration][General]\nbutton=%s\n\n' "$1" "$3"; }
{
cat <<EOF
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=com.viviatech.bar
wallpaperplugin=org.kde.image

EOF
applet 2 com.viviatech.launcher
applet 3 com.atom.test.islanda
applet 4 com.viviatech.button test/live
applet 5 com.viviatech.button atom/clipboard
applet 6 com.viviatech.button test/switch
applet 7 com.viviatech.button nobody/knows
applet 8 com.viviatech.button room/lights
applet 9 com.viviatech.status
applet 10 com.viviatech.clock
cat <<EOF
[Containments][1][General]
AppletOrder=2;3;4;5;6;7;8;9;10
Layout={"version":1,"zones":{"start":[{"id":"launcher","items":[2],"props":{"role":"jewel"}},{"id":"one","items":[4],"props":{}},{"id":"unknown","items":[7],"props":{}}],"center":[{"id":"probe","items":[3],"props":{}}],"end":[{"id":"more","items":[5,6,8],"props":{}},{"id":"status","items":[9],"props":{}},{"id":"clock","items":[10],"props":{}}]},"stash":[]}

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
} > "$t/appletsrc"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=52\n' > "$N/config/plasmashellrc"
cp "$T/pal-base.json" "$PAL"
start_plasma 12
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }
report() { grep -o "ATOM bar 1 {.*}" "$L" | tail -1 | sed 's/^ATOM bar 1 //'; }
at() { report | python3 -c "import json, sys; r = json.load(sys.stdin); x = next(x for i in r['islands'] for x in i['items'] if x[0] == $1); print(round(x[2] + x[4] / 2))"; }
sleep 2; mark "loaded"; shot loaded
a=$(at 4); c=$(at 5); s=$(at 6)
echo "live at $a, clipboard at $c, switch at $s" >> "$N/out/app.log"
mark "live"; $F move "$a" 1220 wait 200 move $((a + 1)) 1226 wait 300 click wait 500
mark "middle"; $F move "$a" 1226 wait 200 click middle wait 400
mark "wheel"; $F wheel -15 wait 200 wheel -15 wait 200 wheel -15 wait 500; shot wheeled
mark "clipboard"; $F move "$c" 1226 wait 200 move $((c + 1)) 1227 wait 300 click wait 1200; shot clipboard
mark "clipboard closed"; $F move "$c" 1226 wait 200 click wait 900
mark "switch"; $F move "$s" 1226 wait 200 move $((s + 1)) 1227 wait 300 click wait 500; shot switch
js 'locked = false; print("unlocked " + !locked)' >> "$N/out/app.log"; sleep 1
K() { $F "$@" wait 350; }
mark "open"; python3 "$REPO/rice.py" bar edit >> "$N/out/app.log" 2>&1; sleep 2.5
idx=$(grep -o "ATOM editor catalog \[.*\]" "$L" | tail -1 | sed 's/^ATOM editor catalog //' | python3 -c "import json, sys; print(json.load(sys.stdin).index('com.viviatech.button#atom/overview'))" 2>/dev/null || echo -1)
echo "overview at shelf row $idx" >> "$N/out/app.log"
mark "to shelf"; K key 103 key 103
if [ "$idx" -ge 0 ]; then for _ in $(seq 1 "$idx"); do $F key 108 wait 60; done; fi
sleep 0.5; shot shelf
mark "bring"; K key 28; sleep 1.5
mark "brought"; K key 28; sleep 0.5; shot brought
mark "done"; K key 1; sleep 2; shot done
o=$(report | python3 -c "import json, sys; r = json.load(sys.stdin); print(next((x[0] for i in r['islands'] for x in i['items'] if x[1] == 'com.viviatech.button' and x[0] > 10), ''))")
echo "overview is applet $o" >> "$N/out/app.log"
js "var w = panelById(1).widgetById($o); w.currentConfigGroup = ['General']; print('its config ' + w.readConfig('button'))" >> "$N/out/app.log"
x=$(at "$o"); mark "overview"; $F move "$x" 1226 wait 200 move $((x + 1)) 1227 wait 300 click wait 700
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(PAL="$pal" T="$t" ATOM_NESTED_W=2560 ATOM_NESTED_H=1440 ATOM_NESTED_SCALE=1.15 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 120 | tail -1)
python3 - "$N" <<'PY'
import json, re, sys
N = sys.argv[1]
log = open(f"{N}/out/plasmashell.log", errors="replace").read()
app = open(f"{N}/out/app.log", errors="replace").read()
def phase(name):
    return next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(name + " ")), "")
def bar(ph):
    b = re.findall(r"ATOM bar 1 (\{.*\})", phase(ph) if ph else log.split("ATOM ## live")[0])
    return json.loads(b[-1]) if b else None
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)) if info and not ok else ""))
    fail |= not ok
b = bar("")
widths = {x[0]: x[4] for i in b["islands"] for x in i["items"]} if b else {}
check("the buttons are on the bar", all(widths.get(i, 0) > 30 for i in (4, 5, 6)), widths)
check("one nobody declares takes no room", widths.get(7, 0) == 0, widths)
check("a click reaches the button's own file, dry in a test", "ATOM test clicked on Virtual-0 dry true" in phase("live"), phase("live")[:400])
check("the middle button too", "ATOM test middle" in phase("middle"), phase("middle")[:300])
check("and the wheel, a notch at a time", re.search(r"ATOM test scrolled [23]", phase("wheel")) is not None, phase("wheel")[:300])
check("the clipboard's button opens its panel", 'ATOM shell kind "clipboard" screen Virtual-0' in phase("clipboard"), phase("clipboard")[:400])
check("and closes it", 'ATOM shell kind ""' in phase("clipboard closed"), phase("clipboard closed")[:400])
check("a switch turns its module on", "ATOM button test/switch toggle true" in phase("switch"), phase("switch")[:300])
rooms = re.findall(r"ATOM island room at (\d+) ", log.split("ATOM ## live")[0])
if widths.get(8, 0) > 0:
    x = next(x for i in b["islands"] for x in i["items"] if x[0] == 8)
    check("the room's lights sit on their own button, not in the status island",
          rooms and abs(int(rooms[-1]) - (x[2] + x[4] / 2)) < 4, (rooms, x))
else:
    print("     (no lights answer here: the room's button stays away)")
check("the shelf lists a button of each", "overview at shelf row -1" not in app, app[-300:])
check("brought in from the shelf it's the one picked", "its config atom/overview" in app, re.findall(r"overview is.*|its config.*", app))
check("and does what it says", "ATOM button atom/overview run" in phase("overview"), phase("overview")[:300])
errs = [l for l in log.splitlines() if ("viviatech.button" in l or "AtomBar" in l or "BarButton" in l or "Live.qml" in l or "qml/Atom/" in l)
        and ("rror" in l or "Cannot" in l or "is not a function" in l or "Unable" in l)]
check("no QML errors from them", not errs, "\n".join(errs[:10]))
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
exit $rc
