#!/bin/bash
# The app drawer (com.viviatech.glimpse) on the other edges of the screen, in nested Plasmas whose whole home is a throwaway one, side by
# side (the top edge: test-glimpse.sh). On each edge: it keeps its room free of a maximized window, resting on it opens nothing, pushing
# against that edge opens it, an app's icon has its windows beside it, whose picture brings it up, and leaving closes it.
#   sides    left, then right (the taskbar at the bottom: it keeps its whole edge), and over a fullscreen window
#   taskbar  never on the taskbar's edge: moved to the top it sends the drawer across, to the bottom, and has it back; a taskbar on a side
#   islands  two screens, a taskbar at the top of one and on the left of the other, with KWin's islands script: the taskbar of the screen
#            the pointer isn't on goes, whatever its edge, and the drawers (one of them along the bottom, like a taskbar) stay
#   classic  the taskbar has the open windows instead (taskbar.windows): no drawer, an open app's icon after the pinned ones, a press on it
#            minimizes the one in front and brings it back, pinned it stays, closed it goes; and the drawer comes back when asked
#   tools/nested/test-drawer.sh [OUT_DIR]        (copies the logs and the shots there)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
export ATOM_NESTED_LOCK=1        # (nothing real is written, and no system bus)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cat > "$t/appletsrc" <<'A'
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

[Containments][1][Applets][4]
immutability=1
plugin=com.viviatech.clock

[Containments][1][General]
AppletOrder=2;3;4
Layout={"version":1,"zones":{"start":[{"id":"go","items":[2],"props":{"role":"jewel"}},{"id":"pins","items":[3],"props":{}}],"center":[],"end":[{"id":"time","items":[4],"props":{}}]},"stash":[]}
Style=islands

[Containments][40]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
A
python3 - "$t" <<'P'
import re, sys
from pathlib import Path
a = Path(sys.argv[1], "appletsrc").read_text()
bar, desk = a.split("[Containments][40]")
two = re.sub(r"\[Containments\]\[1\]", "[Containments][20]", bar).replace("lastScreen=0", "lastScreen=1")
for old, new in (("2", "22"), ("3", "23"), ("4", "24")):
    two = two.replace(f"[Applets][{old}]", f"[Applets][{new}]").replace(f'"items":[{old}]', f'"items":[{new}]')
two = two.replace("AppletOrder=2;3;4", "AppletOrder=22;23;24")
Path(sys.argv[1], "appletsrc2").write_text(bar + two + "[Containments][40]" + desk + "\n[Containments][50]" + desk.replace("lastScreen=0", "lastScreen=1"))
P
cat > "$t/app.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true; width: 600; height: 300; title: Qt.application.arguments.slice(-1)[0]; color: "#203040"; flags: Qt.FramelessWindowHint
    visibility: title === "whole" ? Window.FullScreen : Window.Windowed
    onActiveChanged: console.warn("ATOM-TEST", title, "active", active)
}
Q
cat > "$t/inner.sh" <<I
#!/bin/bash
APP="$t/app.qml"
I
cat >> "$t/inner.sh" <<'I'
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/home.sh"
own_home
start_plasma 7
kw() { python3 -B -c "import sys; sys.path.insert(0, sys.argv[2]); from atom import kwinscript; print(kwinscript.run(sys.argv[1], answer=True))" "$1" "$REPO"; }
# where KWin has the drawer at rest, the taskbar and the big app: NAME [x, y, w, h]
where() { echo "$1 $(kw "const r = w => w ? [w.x, w.y, w.width, w.height].map(Math.round) : null, all = workspace.windowList(), own = all.filter(w => w.pid === $PLASMA_PID && w.dock);
answer(JSON.stringify({ rest: own.map(r).filter(g => Math.min(g[2], g[3]) < 40), bar: own.map(r).filter(g => Math.min(g[2], g[3]) >= 40 && Math.min(g[2], g[3]) <= 80), app: r(all.find(w => w.caption === 'big')) }))")" >> "$N/out/where"; }
app() { qml6 "$APP" -- "$1" >> "$N/out/app.log" 2>&1 & }
edge() { R drawer "edge=$1"; sleep 1.6; }
# push NAME X Y (against the edge) IX IY (the first app's icon) CX CY (its first window's picture): rests beside the edge first, then opens, points, clicks and leaves
push() {
    local rx=$2 ry=$3; [ $2 = 0 ] && rx=5; [ $2 = 1599 ] && rx=1594; [ $3 = 0 ] && ry=5; [ $3 = 899 ] && ry=894
    $F move 800 450 wait 300 move $rx $ry wait 700 & local mouse=$!; sleep 0.9; mark "$1-rested"; wait $mouse
    # (one pointer for it all: each call of fakein plugs a mouse in and out again, and a mouse that's gone never says it left)
    $F move 800 450 wait 200 move $2 $3 wait 900 move $4 $5 wait 1100 move $6 $7 wait 500 click wait 500 move 800 450 wait 900 & mouse=$!
    sleep 2.1; mark "$1-open"; shot "$1"; wait $mouse; mark "$1-left"
}
listen
app big; sleep 1; app small; sleep 1.2
kw 'workspace.windowList().filter(w => w.caption === "big").forEach(w => w.setMaximize(true, true)); answer("ok")' >/dev/null
source "$PART"
stop_plasma
I
cat > "$t/part-sides" <<'I'
edge left; where left; push left 0 500 22 36 200 70
edge right; where right; push right 1599 500 1578 36 1400 70
app whole; sleep 1.5; mark whole
$F move 800 450 wait 200 move 1599 450 wait 1500 move 800 450 wait 600 & mouse=$!; sleep 1.6; mark over; shot over; wait $mouse
I
cat > "$t/part-taskbar" <<'I'
where start
R bar set --bar 1 location=top; sleep 2; where across; push bottom 700 899 36 878 100 780
R bar set --bar 1 location=bottom; sleep 2; where back
edge bottom; where kept             # (asked for the taskbar's own edge: it stays across from it)
R bar set --bar 1 location=left; sleep 2; where free
R drawer show=off; sleep 1.5; where hidden
I
cat > "$t/part-islands" <<'I'
cp "$REPO/kwin/rice_islands/contents/ui/main.qml" "$N/islands.qml"
R bar set --bar 1 location=top; R bar set --bar 20 location=left; sleep 2.5
sid=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadDeclarativeScript "$N/islands.qml" rice_islands_test)
qdbus6 org.kde.KWin /Scripting/Script$sid org.kde.kwin.Script.run
lit() { echo "$1 $(kw "answer(JSON.stringify(workspace.windowList().filter(w => w.pid === $PLASMA_PID && w.dock && Math.min(w.width, w.height) < 100).map(w => [w.output.name, w.caption, Math.min(w.width, w.height) < 40 ? 'rest' : 'bar', Math.round(w.opacity * 100) / 100])))")" >> "$N/out/where"; }
sleep 2; $F move 800 450 wait 1200; lit first
$F move 2400 450 wait 1200; lit second
I
cat > "$t/part-classic" <<'I'
icon() { grep -o 'ATOM app icons .*' "$L" | tail -1 | sed 's/^[^[]*//' | python3 -c 'import json, sys; a = [i for i in json.load(sys.stdin) if not i["pinned"]] or [{"x": 2, "y": 2}]; print(a[0]["x"], a[0]["y"])'; }
small() { echo "$1 $(kw 'answer(JSON.stringify(workspace.windowList().filter(w => w.normalWindow).map(w => [w.caption, w.minimized])))')" >> "$N/out/where"; }
where drawer; mark drawer
R set taskbar.windows bar; sleep 2; where classic; shot classic; mark classic
$F move $(icon) click wait 900; small pressed; $F move $(icon) click wait 900; small again
$F move 800 450; kw 'workspace.windowList().filter(w => w.caption === "big" || w.caption === "small").forEach(w => w.closeWindow()); answer("ok")' > /dev/null; sleep 2; mark closed
R set taskbar.windows drawer; sleep 2; where back
I
chmod +x "$t/inner.sh"
for p in sides taskbar islands classic; do
    src=$t/appletsrc; screens=1; [ $p = islands ] && src=$t/appletsrc2 && screens=2
    ATOM_NESTED_OUTPUTS=$screens ATOM_NESTED_ID=${ATOM_NESTED_ID:-drawer}-$p PART="$t/part-$p" "$here/run.sh" --plasma "$src" "$t/inner.sh" 90 > "$t/$p.n" 2>"$t/$p.err" &
done
wait
python3 - "$(tail -1 "$t/sides.n")" "$(tail -1 "$t/taskbar.n")" "$(tail -1 "$t/islands.n")" "$copy_to" "$(tail -1 "$t/classic.n")" <<'PY'
import json, re, shutil, sys
from pathlib import Path
bad = 0


def check(ok, what, more=""):
    global bad
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"   {more}"))
    bad += not ok


def read(n, name):
    out = Path(n, "out")
    if sys.argv[4]:
        shutil.copytree(out, Path(sys.argv[4], name), dirs_exist_ok=True)
    where = {l.split(" ", 1)[0]: json.loads(l.split(" ", 1)[1] or "null") for l in (out / "where").read_text().splitlines()} if (out / "where").exists() else {}
    return where, (out / "plasmashell.log").read_text(errors="replace"), (out / "app.log").read_text(errors="replace")


def part(log, a, b):
    return log.split(f"## {a}", 1)[-1].split(f"## {b}", 1)[0]


def walked(log, app, name):
    before = log.split(f"## {name}-rested")[0]
    check("glimpse opens" not in before.rsplit("## ", 1)[-1], f"{name}: resting beside the edge opens nothing")
    went = part(log, name + "-rested", name + "-left")
    check(went.count("glimpse opens") == 1, f"{name}: pushing against the edge opens it, once", went[-400:])
    check(went.count("glimpse closes") == 1, f"{name}: and leaving closes it", went[-400:])


W, H = 1600, 900
where, log, app = read(sys.argv[1], "sides")
for e in ("left", "right"):
    r = where.get(e) or {"rest": [], "bar": [], "app": None}
    check(len(r["rest"]) == 1 and len(r["bar"]) == 1, f"{e}: one window along the edge", r)
    if len(r["rest"]) != 1 or len(r["bar"]) != 1:
        continue
    (x, y, w, h), (bx, by, bw, bh), a = r["rest"][0], r["bar"][0], r["app"]
    check((x == 0 if e == "left" else x + w == W) and y == 0 and h == H - bh, f"{e}: from the top to the taskbar", r)
    check((bx, bw) == (0, W), f"{e}: the taskbar keeps its whole edge", r)
    check(a[0] > 2 if e == "left" else a[0] == 0 and a[2] < W - 2, f"{e}: a maximized window keeps clear of it", r)
    walked(log, app, e)
check(part(log, "whole", "over").count("glimpse opens") == 1, "it opens over a fullscreen window, once the pointer has waited there", part(log, "whole", "over")[-400:])
check(app.count("big active true") >= 1, "a press on a window's picture brings that window up", app)
errors = sorted(set(re.findall(r"^.*(?:TypeError|ReferenceError|Binding loop|not a type|Cannot).*$", log, re.M)))
check(not errors, "sides: no errors", errors[:4])

where, log, app = read(sys.argv[2], "taskbar")
at = {}
for k, r in where.items():
    g = r["rest"][0] if len(r["rest"]) == 1 else None
    at[k] = "" if not g else ("top" if g[1] == 0 else "bottom" if g[1] + g[3] == H else "?") if g[2] > g[3] else ("left" if g[0] == 0 else "right")
check(at.get("start") == "top", "with the taskbar at the bottom it's at the top", at)
check(at.get("across") == "bottom", "a taskbar that goes to the top sends it to the bottom", at)
walked(log, app, "bottom")
check(at.get("back") == "top", "... and it has the top again when the taskbar leaves it", at)
check(at.get("kept") == "top", "asked for the taskbar's own edge it stays across from it", at)
check(at.get("free") == "bottom", "... and is there as soon as the taskbar is elsewhere", at)
check(where.get("hidden", {}).get("rest") == [], "hidden, it takes nothing", where.get("hidden"))
errors = sorted(set(re.findall(r"^.*(?:TypeError|ReferenceError|Binding loop|not a type|Cannot).*$", log, re.M)))
check(not errors, "taskbar: no errors", errors[:4])

where, log, app = read(sys.argv[3], "islands")
for name, here, there in (("first", "Virtual-0", "Virtual-1"), ("second", "Virtual-1", "Virtual-0")):
    ws = where.get(name) or []
    of = lambda scr, what: [w[3] for w in ws if w[0] == scr and w[2] == what]
    check(of(here, "bar") == [1] and of(there, "bar") == [0], f"islands: the pointer on the {name} screen: its taskbar shows, the other's doesn't", ws)
    check(of(here, "rest") == [1] and of(there, "rest") == [1], "islands: ... and the drawers stay on both", ws)

where, log, app = read(sys.argv[5], "classic")
r = lambda k: where.get(k) or {}
check(len(r("drawer").get("rest", [])) == 1 and r("classic").get("rest") == [], "classic: on the taskbar there's no drawer", where)
check((r("classic").get("app") or [0, 9])[1] == 0, "classic: a maximized window has the whole edge", r("classic"))
icons = lambda a, b: [i for i in json.loads((re.findall(r"ATOM app icons \S+ (\[.*\])", log.split(f"## {a}")[0] if b == "before" else part(log, a, b)) or ["[]"])[-1]) if not i["pinned"]]
check(icons("drawer", "before") == [], "classic: before, only the pinned apps are on it", icons("drawer", "before"))
now = icons("classic", "before")
check(len(now) == 1 and now[0]["windows"] == 2, "classic: an open app has its icon, one for its two windows", now)
minimized = lambda k: sorted(w[0] for w in where.get(k) or [] if w[1])
check(len(minimized("pressed")) == 1, "classic: a press minimizes the one in front", where.get("pressed"))
check(minimized("again") != minimized("pressed"), "classic: ... and the next press does as much for the window in front then", where.get("again"))
check(icons("closed", "before") == [], "classic: closed, its icon goes", icons("closed", "before"))
check(len(r("back").get("rest", [])) == 1, "classic: the drawer comes back when asked", r("back"))
errors = sorted(set(re.findall(r"^.*(?:TypeError|ReferenceError|Binding loop|not a type|Cannot).*$", log, re.M)))
check(not errors, "classic: no errors", errors[:4])
sys.exit(bad > 0)
PY
code=$?
[ -n "$copy_to" ] && echo "logs and shots: $copy_to"
exit $code
