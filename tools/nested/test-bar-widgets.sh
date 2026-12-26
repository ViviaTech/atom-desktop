#!/bin/bash
# What each of the taskbar's own widgets has to set (taskbar.<widget>.*, on its sheet in Customize), on a nested Plasma's real bar in a throwaway
# home: the launcher's mark and the page it opens on, the pins (their mark, their counts, their order on the sheet, unpinned and back), the
# rings, the system's icons, the quiet apps, the power button that locks, the clock. By how long each is on the bar and what the shell says.
#   tools/nested/test-bar-widgets.sh [OUT_DIR]      (copies the logs and the shots there)       exit 0 = all good
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID="${ATOM_NESTED_ID:-barwidgets}"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export WALLS="$t/walls"
mkdir -p "$WALLS"
python3 -c "from PIL import Image; import sys; Image.linear_gradient('L').resize((1600, 900)).convert('RGB').point(lambda v: 20 + v // 5).save(sys.argv[1])" "$WALLS/night.png"
python3 - "$t/appletsrc" <<'PY'
import json, sys
on = [(2, "launcher"), (3, "glimpse"), (4, "sysstats"), (5, "status"), (6, "session"), (7, "clock")]
isl = lambda i, *a: {"id": i, "items": list(a), "props": {}}
layout = {"version": 1, "zones": {"start": [isl("go", 2) | {"props": {"role": "jewel"}}, isl("pins", 3)], "center": [], "end": [isl("rings", 4), isl("status", 5, 6), isl("time", 7)]}, "stash": []}
pins = ",".join(f"applications:org.kde.{a}.desktop" for a in ("dolphin", "konsole", "spectacle"))
open(sys.argv[1], "w").write("\n".join(
    ["[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n"]
    + [f"[Containments][1][Applets][{i}]\nimmutability=1\nplugin=com.viviatech.{p}\n" for i, p in on]
    + [f"[Containments][1][Applets][3][Configuration][General]\nlaunchers={pins}\n",
       f"[Containments][1][General]\nAppletOrder=2;3;4;5;6;7\nLayout={json.dumps(layout, separators=(',', ':'))}\nStyle=islands\n",
       "[Containments][40]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=0\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n"]))
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/home.sh"
source "$REPO/tools/nested/news.sh"
own_home
python3 "$REPO/tools/nested/sniwatcher.py" >> "$A" 2>&1 & watcher=$!
start_plasma 9
R "$HOME/Pictures/Wallpapers/night.png" --screen all; settled
listen
apps=""
for a in trayalpha traybeta; do python3 "$REPO/tools/nested/trayapp.py" $a >> "$A" 2>&1 & apps="$apps $!"; done
$F move 700 300 wait 1500
step() { mark "$1"; echo "$1" >> "$N/out/steps"; shift; for s; do R set ${s%%=*} "${s#*=}"; done; sleep 1.6; }
step start; shot start
step clock.long taskbar.clock.date=long taskbar.clock.secs=on; shot clock
step clock.bare taskbar.clock.date=off taskbar.clock.secs=off
step rings.one taskbar.sys.cpu=off taskbar.sys.gpu=off; shot rings
step rings.none taskbar.sys.mem=off; shot rings.none
step icons.few taskbar.tray.wifi=off taskbar.tray.vol=off; shot icons
step quiet.all taskbar.tray.apps=all; shot quiet
step quiet.hide taskbar.tray.apps=hide; shot hidden
step pins.line taskbar.pins.run=underline
python3 - <<'P'
import dbus
n = dbus.Interface(dbus.SessionBus().get_object("org.freedesktop.Notifications", "/org/freedesktop/Notifications"), "org.freedesktop.Notifications")
for i in range(3):
    n.Notify("Konsole", 0, "utilities-terminal", f"Done {i}", "A long job", [], {"desktop-entry": "org.kde.konsole"}, 2000)
P
sleep 4; step pins.news; shot news
step pins.nonews taskbar.pins.badge=off; shot nonews
step mark.os taskbar.launcher.mark=os; shot mark.os
step mark.own taskbar.launcher.mark=yours taskbar.launcher.own=applications-games; shot mark.own
step opens taskbar.launcher.opens=apps; post open '{"panel":"launcher","screen":"Virtual-0"}'; sleep 2.5; shot apps; $F key 1 wait 1200
step last taskbar.launcher.opens=last; post open '{"panel":"launcher","screen":"Virtual-0"}'; sleep 2.5; shot last; $F key 1 wait 1200
# the power button: a click locks, held it's the power page
step power taskbar.power.opens=lock
P=$(grep -o 'ATOM island power at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $5, $6}')
$F move $P wait 300 click wait 700; mark "held"; $F move $P wait 200 press wait 1100 release wait 1400; shot power; $F key 1 wait 1200
# the small Control Center
step small taskbar.tray.opens=small
C=$(grep -o 'ATOM island quick at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $5, $6}')
$F move ${C:-2 2} wait 300 click wait 1400; shot small; $F key 1 wait 900
# their sheets
customize "taskbar pins"; sleep 2.6; mark "sheet"; shot sheet.pins
$F move 700 300 wait 300 drag $(at "Dolphin") $(at "Spectacle") wait 1500; mark "dragged"; cp "$N/config/plasma-org.kde.plasma.desktop-appletsrc" "$N/out/pins.dragged"; shot sheet.dragged
press "Konsole"; shot sheet.menu; post menu '{"name": "Unpin"}'; sleep 1.5; cp "$N/config/plasma-org.kde.plasma.desktop-appletsrc" "$N/out/pins.unpinned"
undo; sleep 1; cp "$N/config/plasma-org.kde.plasma.desktop-appletsrc" "$N/out/pins.undone"
press "Pin another app"; shot sheet.add; $F type "kate" wait 700; shot sheet.kate; $F key 1 wait 300 key 1 wait 500
for w in go rings status time; do customize "taskbar $w"; sleep 2; shot "sheet.$w"; done
customize "taskbar status 5"; sleep 2; shot sheet.icons; press "Network"; shot sheet.wifi
for i in 1 2 3 4; do $F key 1 wait 700; done
kill $apps $watcher; stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 200 | tail -1)
python3 - "$N/out" <<'PY'
import json, re, sys
from pathlib import Path
N = Path(sys.argv[1])
def text(f): return (N / f).read_text(errors="replace") if (N / f).exists() else ""
log = text("plasmashell.log")
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)[:700]) if not ok else ""))
    fail |= not ok
steps = text("steps").split()
def part(s): return log.split(f"ATOM ## {s} ")[-1].split("ATOM ## ")[0]
# how long each widget is on the bar, as of each step (what a step doesn't change keeps its last)
long, now = {}, {}
for i, s in enumerate(steps):
    for m in re.finditer(r"^qml: ATOM bar 1 (\{.*\})", (log.split("ATOM ## start ")[0] if not i else "") + part(s), re.M):
        try:
            for isl in json.loads(m[1])["islands"]: now |= {a[0]: a[4] for a in isl["items"]}
        except ValueError:
            pass        # (a line cut short)
    long[s] = dict(now)
L = lambda s, w: long.get(s, {}).get(w, 0)
check("the clock is longer with the whole date and the seconds", L("clock.long", 7) > L("start", 7) * 1.5, (L("start", 7), L("clock.long", 7)))
check("...and shorter without them", 0 < L("clock.bare", 7) < L("start", 7), L("clock.bare", 7))
check("a ring less, and one more", 0 < L("rings.one", 4) < L("start", 4), (L("start", 4), L("rings.one", 4)))
check("without any, there's still a way in", L("rings.none", 4) == L("rings.one", 4), L("rings.none", 4))
check("two of the system's icons less", L("icons.few", 5) < L("rings.none", 5) or L("icons.few", 5) < L("start", 5), (L("start", 5), L("icons.few", 5)))
said = lambda s: (re.findall(r"ATOM tray stack (\d+) alone (\d+)", part(s)) or [("", "")])[-1]
check("each quiet app by itself", said("quiet.all") == ("0", "2") and L("quiet.all", 5) > L("icons.few", 5), said("quiet.all"))
check("...or none on the bar", said("quiet.hide") == ("0", "0") and L("quiet.hide", 5) < L("quiet.all", 5), said("quiet.hide"))
check("the power button locks", "ATOM power button run lock" in part("power"), part("power")[-300:])
check("...and held, it's the power page", 'shell kind "power"' in part("held") and "run lock" not in part("held"), part("held")[-300:])
check("the system's icons open the small Control Center", 'shell kind "quick"' in part("small"), part("small")[-300:])
def pins(f):
    m = re.findall(r"^launchers=(.*)$", text(f), re.M)
    return [re.sub(r".*org\.kde\.(\w+)\.desktop.*", r"\1", x) for x in m[-1].split(",")] if m else []
check("a pin dragged to its place", pins("pins.dragged") == ["konsole", "spectacle", "dolphin"], pins("pins.dragged"))
check("one unpinned", pins("pins.unpinned") == ["spectacle", "dolphin"], pins("pins.unpinned"))
check("...and back", pins("pins.undone") == pins("pins.dragged"), pins("pins.undone"))
lost = text("lost")
check("everything it pressed was there", not lost, lost)
bad = sorted({x for x in log.splitlines() if re.search(r"(com\.viviatech|qml/Atom).*(Error|undefined|not a |Unable|loop|Cannot|Invalid)", x)})
check("no errors in the log", not bad, bad[:6])
wrong = [x for x in text("rice.log").splitlines() if x.startswith("exit ") and not x.startswith("exit 0")]
check("every command went well", not wrong, wrong)
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp -r "$N/out/." "$copy_to/"
rm -rf "${N:?}/home"
echo "logs: $N/out"
exit $rc
