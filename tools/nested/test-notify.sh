#!/bin/bash
# Notifications (nested Plasma): plasmashell owns the notification server without the stock tray, a
# message grows a card out of the status island, more from the same chat merge into it (+n), another app
# gets its own card, they leave on their own, and the app keeps the keyboard. In another corner and for another time, where
# that was chosen. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID="${ATOM_NESTED_ID:-notify}" WALLS="$t/walls"; mkdir -p "$WALLS"     # (what it writes stays inside)
cat > "$t/appletsrc" <<'A'
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][1][Applets][2]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][Applets][3]
immutability=1
plugin=org.kde.plasma.panelspacer

[Containments][1][Applets][4]
immutability=1
plugin=com.viviatech.status

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.shell

[Containments][1][General]
AppletOrder=2;3;4;5
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/home.sh"
own_home
start_plasma 7
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
for i in $(seq 30); do grep -q "island a at" "$L" && break; sleep 0.3; done
for i in $(seq 30); do grep -q "app active true" "$N/out/app.log" && break; sleep 0.3; done      # (its window is up)
step() { mark "$1"; echo "## $1" >> "$N/out/app.log"; }
step "focus app";      $F move 800 450 click wait 300 type "a" wait 300
echo "server: $(busctl --user status org.freedesktop.Notifications 2>&1 | grep -E '^Comm=')" >> "$N/out/app.log"
step "message";        notify-send -a ZapZap -i com.rtosta.zapzap "Ana" "are you coming tonight?"; $F wait 180; shot n-grow; $F wait 900; shot n-one
step "same chat";      notify-send -a ZapZap -i com.rtosta.zapzap "Ana" "the others are already here"; sleep 0.3; notify-send -a ZapZap -i com.rtosta.zapzap "Ana" "🎉"; $F wait 900; shot n-merged
step "other app";      notify-send -a Discord -i discord "#general · Nuno" "pushed the new build, check it out"; $F wait 900; shot n-two
step "type b";         $F type "b" wait 300
step "wait";           sleep 8; shot n-gone
B=$(grep -o 'ATOM island control at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $5, $6}')
step "open control";   $F move $B click wait 1300; shot n-history
step "esc";            $F key 1 wait 600
R set notices.stay 3; R set notices.corner tr; sleep 0.6
step "top right";      notify-send -a Discord -i discord "Up here" "in the corner"; $F wait 1200; shot n-corner; sleep 3.4
R set notices.stay 9; R set notices.corner tl; sleep 0.6
step "top left";       notify-send -a Discord -i discord "Over there" "for longer"; $F wait 1200; sleep 9.4
step end
step end
kill $app; stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 90 | tail -1)
L="$N/out/plasmashell.log"
fail=0
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "plasmashell owns the notification server" 'server: Comm=plasmashell' "$N/out/app.log"
check "the app kept the keyboard" 'app typed "ab"' "$N/out/app.log"
python3 - "$L" <<'PY' || fail=1
import re, sys
log, bad = open(sys.argv[1], errors="replace").read(), 0
def check(ok, what, more):
    global bad
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"   {more}"))
    bad |= not ok
at = {n: (int(x), int(y)) for n, x, y in re.findall(r"ATOM card at card (.+?) (-?\d+) (-?\d+)", log)}
stayed = {n: int(t) / 10 for n, t in re.findall(r"ATOM card leaves (.+?) after (\d+)", log)}
near = lambda n, x, y: n in at and abs(at[n][0] - x) < 60 and abs(at[n][1] - y) < 90
check(at.get("#general · Nuno", (0, 0))[1] > 600, "they come in over the taskbar", at)
check(near("Up here", 1390, 60), "or at the top right", at)
check(near("Over there", 210, 60), "or at the top left", at)
check(5.8 < stayed.get("#general · Nuno", 0) < 7.2, "for six seconds", stayed)
check(2.8 < stayed.get("Up here", 0) < 4, "or for three", stayed)
check(8.8 < stayed.get("Over there", 0) < 10, "or for nine", stayed)
sys.exit(bad)
PY
errs=$(grep -E "Toasts|Notify|status|Atom" "$L" | grep -E "Error|TypeError|ReferenceError|Cannot|Unable|not a type|is not defined|Could not set|Binding loop|Invalid property|no panel for" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
