#!/bin/bash
# The first steps after an install (atom/welcome.py, qml/Atom/Welcome.qml) in a nested Plasma with a state of its own: an
# install that finishes in a running session brings the card up by itself; each tile opens the real thing and leaves the
# card small above the taskbar, with a tick on what was tried; a plasmashell that only restarts finds it small, the next
# login brings the card once more, and Done ends it for good. Nothing of the real state is read or written, and logging
# out is only the power page on that action.
# Two sessions side by side: the install's, and the login after it.
#   tools/nested/test-welcome.sh [OUT_DIR]      (copies the logs and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
applet() { printf '[Containments][%s][Applets][%s]\nimmutability=1\nplugin=%s\n\n' "$1" "$2" "$3"; }
{
printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n\n'
applet 1 2 com.viviatech.launcher
applet 1 3 com.atom.test.islanda
applet 1 4 com.viviatech.status
applet 1 5 com.viviatech.clock
printf '[Containments][1][General]\nAppletOrder=2;3;4;5\n\n'
printf '[Containments][7]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=3\nplugin=org.kde.panel\nwallpaperplugin=org.kde.image\n\n'
applet 7 8 com.viviatech.glimpse
printf '[Containments][20]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=0\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n\n[Containments][20][Wallpaper][org.kde.image][General]\nImage=file://%s\n\n' "$wall"
} > "$t/appletsrc"
cat > "$t/app.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window { visible: true; width: 700; height: 420; title: "user app"; color: "#203040"; onActiveChanged: console.warn("ATOM-TEST app active", active) }
Q
cat > "$t/common.sh" <<I
APP=$t/app.qml
I
cat >> "$t/common.sh" <<'I'
source "$ATOM_NESTED/env.sh"
export ATOM_WELCOME_FILE="$HOME/.local/state/rice/welcome.json"         # (the session's own copy of the folder: ATOM_NESTED_LOCK)
rm -f "$ATOM_WELCOME_FILE"
state() { echo "$1 $(tr -d '\n' < "$ATOM_WELCOME_FILE" 2>/dev/null)" >> "$N/out/state.log"; }
small() { grep -o 'ATOM welcome small at.*' "$L" | tail -1 | awk '{print $5, $6}'; }        # the small one's middle, and its cross
cross() { grep -o 'ATOM welcome small at.*' "$L" | tail -1 | awk '{print $8, $6}'; }
begin() { python3 -c "import sys; sys.path.insert(0, '$REPO'); from atom import welcome; welcome.begin()"; }
I
cat > "$t/install.sh" <<I
#!/bin/bash
source "$t/common.sh"
I
cat >> "$t/install.sh" <<'I'
start_plasma 8
mark "quiet"; sleep 4
mark "begun"; begin; state begun; sleep 5; shot card
# an app that starts with the session takes the keyboard: the card stays its moment
mark "stolen"; qml6 "$APP" >> "$N/out/app.log" 2>&1 & app=$!
sleep 2; mark "folds"; sleep 9; shot folds
kill $app; sleep 0.5
mark "back"; $F move $(small) wait 300 click wait 1100
mark "walk"; $F key 108 wait 200 key 106 wait 200 key 108 wait 300; shot walk; $F key 105 wait 200 key 103 wait 200
mark "launcher"; $F key 28 wait 2200 key 1 wait 1200
mark "again"; $F move $(small) wait 300 click wait 1100
mark "edge"; $F key 108 wait 150 key 106 wait 200 key 28 wait 1000; shot edge; sleep 5.5
mark "look"; $F move $(small) wait 300 click wait 1100 key 108 wait 150 key 108 wait 200 key 28 wait 2500; $F key 1 wait 1200
state tried
mark "restarted"; stop_plasma; start_plasma 8; sleep 3; shot small
mark "outside"; $F move $(small) wait 300 click wait 1100 move 1500 200 wait 100 click wait 800
mark "end"
stop_plasma
I
cat > "$t/login.sh" <<I
#!/bin/bash
source "$t/common.sh"
I
cat >> "$t/login.sh" <<'I'
begin
python3 - <<'P'
import json, os
f = os.environ["ATOM_WELCOME_FILE"]
st = json.load(open(f)); st.update(session="another", opened=True, tried=["launcher", "edge", "look"]); json.dump(st, open(f, "w"))
P
mark "relogin"; start_plasma 8; sleep 5; shot relogin; state relogin
mark "logout"; $F key 108 wait 150 key 103 wait 200 key 103 wait 200 key 28 wait 1500; shot logout; $F key 1 wait 1200
mark "control"; $F move $(small) wait 300 click wait 1100 key 108 wait 150 key 108 wait 150 key 106 wait 200 key 28 wait 1300; shot control; $F key 1 wait 900; shot all
mark "asked"; python3 "$REPO/rice.py" welcome open; sleep 1.4; $F key 1 wait 800
mark "manager"; qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post managerOpen "{\"sec\": \"system\", \"at\": $(date +%s)}"
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; sleep 3; shot manager
mark "entry"; $F key 28 wait 1500; shot entry; $F key 1 wait 1000
mark "cross"; $F move $(cross) wait 300 click wait 900; shot gone; state end
mark "end"
stop_plasma
I
chmod +x "$t/install.sh" "$t/login.sh"
one() { ATOM_NESTED_LOCK=1 ATOM_NESTED_ID="${ATOM_NESTED_ID:-}first$1" "$here/run.sh" --plasma "$t/appletsrc" "$t/$1.sh" 120 | tail -1 > "$t/$1.N"; }
one install & one login & wait
N="$(cat "$t/install.N") $(cat "$t/login.N")"
python3 - $N <<'PY'
import json, re, sys
log = "".join(open(f"{N}/out/plasmashell.log", errors="replace").read() for N in sys.argv[1:])
state = {l.split(" ", 1)[0]: json.loads(l.split(" ", 1)[1]) for N in sys.argv[1:] for l in open(f"{N}/out/state.log").read().splitlines() if " {" in l}
def phase(name):
    return next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(name + " ")), "")
def kinds(name):
    return re.findall(r'ATOM shell kind "(\w*)"', phase(name))
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)[:500]) if not ok else ""))
    fail |= not ok
check("nothing without an install", "welcome" not in phase("quiet").replace("ATOM ## ", ""), kinds("quiet"))
check("an install that finishes brings the card by itself", kinds("begun") == ["welcome"], kinds("begun"))
at = re.search(r"ATOM sheet at welcome (-?\d+) (-?\d+) (\d+) (\d+)", phase("begun"))
if at:
    x, y, w, h = map(int, at.groups())
    check("in the middle of the screen, a little above it", abs(x + w / 2 - 800) <= 2 and 60 < y + h / 2 < 450, at.groups())
else:
    check("the card's place", False, phase("begun"))
check("it stays its moment when an app takes the keyboard", kinds("stolen") == [], kinds("stolen"))
check("then it goes small, the app keeps the keyboard", kinds("folds") == [""], kinds("folds"))
check("a click on the small one brings it back", kinds("back") == ["welcome"], kinds("back"))
# (a controller connected to this PC takes the Control Center's place on the card; the first key only shows where they start)
pad = "Use your controller" in phase("walk")
# (this setup has a bar at the bottom and KDE's panel on top: the app drawer stands on neither)
check("the keys walk its tiles", re.findall(r'ATOM welcome focus tile "([^"]*)"', phase("walk")) == ["Open the launcher", "Touch the right edge", "Use your controller" if pad else "Open the Control Center", "Make it yours", "Open the launcher"],
      re.findall(r"ATOM welcome (?:keys|focus).*", phase("walk")))
check("Open the launcher opens it", "launcher" in kinds("launcher"), kinds("launcher"))
check("Touch the right edge shows the app drawer, for a moment", "ATOM glimpse opens" in phase("edge") and "ATOM glimpse closes" in phase("edge"), phase("edge")[:500])
check("Make it yours opens the Customize page", "customize" in kinds("look") and "ATOM welcome tried look" in phase("look"), phase("look")[:500])
check("what was tried is remembered", state.get("tried", {}).get("tried") == ["launcher", "edge", "look"], state.get("tried"))
check("a restarted plasmashell finds it small", kinds("restarted") == [] and "ATOM welcome small at" in phase("restarted"), kinds("restarted"))
check("a click elsewhere leaves it small", kinds("outside") == ["welcome", ""], kinds("outside"))
check("the next login brings it once more", kinds("relogin") == ["welcome"] and state.get("relogin", {}).get("logins") == 1, (kinds("relogin"), state.get("relogin")))
check("Log out is the power page on that action, over nothing done yet", kinds("logout") == ["power", ""] and "ATOM power" in phase("logout"), phase("logout")[:900])
if not pad:
    check("Open the Control Center opens it", "control" in kinds("control") and "ATOM welcome tried control 4 of 4" in phase("control"), phase("control")[:500])
check("`atom welcome open` brings it back", kinds("asked")[:1] == ["welcome"], kinds("asked"))
check("Atom Manager has it", kinds("manager") == ["launcher"] and kinds("entry")[:1] == ["welcome"], (kinds("manager"), kinds("entry")))
check("the cross ends it", "ATOM welcome done" in phase("cross") and state.get("end", {}).get("done") is True, (phase("cross")[:300], state.get("end")))
bad = [x for x in log.splitlines() if re.search(r"[Ww]elcome(Pill)?(\.qml|\b).*(Error|Warning|undefined|Cannot|No such|loop)", x)]
check("no errors of the card's in the log", not bad, bad[:4])
sys.exit(fail)
PY
r=$?
[ -n "$copy_to" ] && for p in install login; do mkdir -p "$copy_to/$p" && cp -r "$(cat "$t/$p.N")/out/." "$copy_to/$p/"; done
exit $r
