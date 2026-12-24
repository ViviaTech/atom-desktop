#!/bin/bash
# Glimpse's resting band is ONE window (band + strip), in a nested Plasma: it keeps its strip free of maximized
# windows, a click on its see-through corners reaches the app under them, resting on the strip opens nothing, pushing
# against the edge opens the band, and leaving the band closes it. The corner over a maximized window's buttons is the
# window's: a pointer thrown there opens nothing, and a click closes the window. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cat > "$t/appletsrc" <<'A'
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][1][Applets][11]
immutability=1
plugin=com.viviatech.glimpse

[Containments][1][Applets][12]
immutability=1
plugin=com.viviatech.shell

[Containments][1][Applets][13]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][General]
AppletOrder=11;12;13

[Containments][3]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
A
cat > "$t/app.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true; width: 600; height: 300; title: "user app"; color: "#203040"; flags: Qt.FramelessWindowHint
    MouseArea { anchors.fill: parent; onPressed: mouse => console.warn("ATOM-TEST app pressed", Math.round(mouse.x), Math.round(mouse.y)) }
}
Q
cat > "$t/inner.sh" <<I
#!/bin/bash
APP="$t/app.qml"
I
cat >> "$t/inner.sh" <<'I'
source "$ATOM_NESTED/env.sh"
start_plasma 7
kw() { python3 -B -c "import sys; sys.path.insert(0, sys.argv[2]); from atom import kwinscript; print(kwinscript.run(sys.argv[1], answer=True))" "$1" "$REPO"; }
bands='workspace.windowList().filter(w => w.pid === PID && w.dock && w.output && w.y <= 1 && w.width >= w.output.geometry.width - 2 && w.height < 120).map(w => Math.round(w.height))'
echo "bands $(kw "answer(JSON.stringify(${bands/PID/$PLASMA_PID}))")" >> "$N/out/state.log"
qml6 "$APP" >> "$N/out/app.log" 2>&1 & app=$!
$F move 700 450 wait 300 click; sleep 2
kw 'workspace.windowList().filter(w => w.caption === "user app").forEach(w => w.setMaximize(true, true)); answer("ok")' >/dev/null; sleep 1.5
top=$(kw 'answer(workspace.windowList().filter(w => w.caption === "user app").map(w => Math.round(w.y)).join(","))')
echo "app top $top" >> "$N/out/state.log"
# the see-through corner under the strip: the app's
$F move 700 $((top + 40)) wait 200 move 700 $((top + 4)) wait 300 click wait 400
# on the strip, not at its edge: nothing opens
$F move 700 $((top - 3)) wait 900; mark rested; shot rested
# one pointer for both: each call of fakein plugs a mouse in and out again, and a mouse that's gone never says it left
$F move 720 0 wait 1500 move 720 700 wait 1700 & mouse=$!
sleep 1; mark pushed; shot pushed; sleep 1.2; mark left; shot left; wait $mouse
# thrown at the corner: it meets the edge on the way, then runs along it
$F move 900 500 wait 300 glide 900 500 1300 0 60 glide 1300 0 1599 0 40 wait 700 & mouse=$!
sleep 1; mark thrown; shot corner; wait $mouse
mark still; $F move 1000 400 wait 200 move 1000 0 wait 700 move 1000 700 wait 900; mark edge     # (clear of the corner at a TV's sizes too)
$F move 1590 0 wait 300 click wait 900
kill -0 $app 2>/dev/null && echo "app still there" >> "$N/out/state.log"
mark closed
$F move 1300 400 wait 200 move 1590 0 wait 800 & mouse=$!; sleep 0.9; mark free; shot free; wait $mouse
kill $app 2>/dev/null; stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 120 | tail -1)
L="$N/out/plasmashell.log"
cat "$N/out/state.log"; cat "$N/out/app.log" | grep ATOM-TEST
fail=0
check() { if [ "$2" = 1 ]; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
top=$(sed -n 's/^app top //p' "$N/out/state.log")
check "one window along the top edge, taller than its strip" \
    "$(python3 -c "import json,sys; b=json.loads(sys.argv[1]); print(int(len(b) == 1 and b[0] > int(sys.argv[2]) + 4))" "$(sed -n 's/^bands //p' "$N/out/state.log")" "${top:-0}")"
check "a maximized window keeps clear of the strip"       "$([ "${top:-0}" -gt 2 ] && echo 1)"
check "a click under the strip is the app's"              "$(grep -c 'app pressed 700 4$' "$N/out/app.log")"
check "resting on the strip opens nothing"                "$(sed '/## rested/,$d' "$L" | grep -c 'glimpse opens' | grep -c '^0$')"
check "pushing the edge opens the band, once"             "$(sed '/## left/,$d' "$L" | grep -c 'glimpse opens')"
check "leaving the band closes it"                       "$(sed '/## left/,$d' "$L" | grep -c 'glimpse closes')"
part() { sed -n "/## $1/,/## $2/p" "$L"; }
check "thrown at a window's corner, nothing opens"      "$(part left still | grep -c 'glimpse opens' | grep -c '^0$')"
check "elsewhere on the edge it does"                    "$(part still edge | grep -c 'glimpse opens')"
check "a click in the corner closes the window"          "$(part edge closed | grep -c 'glimpse corner closes')"
check "and it's gone"                                    "$(grep -c 'app still there' "$N/out/state.log" | grep -c '^0$')"
check "with no window there the corner opens the band"  "$(part closed free | grep -c 'glimpse opens')"
if grep -E "(TypeError|ReferenceError|Cannot assign|is not a function|not a type)" "$L" | grep -i glimpse; then fail=1; fi
echo "logs: $N/out"
exit $fail
