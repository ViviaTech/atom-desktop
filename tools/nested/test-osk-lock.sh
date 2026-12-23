#!/bin/bash
# The on-screen keyboard on KWin's real lock screen (kscreenlocker), and unlocking with a controller alone. Six nested
# sessions side by side (run.sh's ATOM_NESTED_LOCK: a password of the test's, nothing reaches the user's account):
#   perms   with KWin's real permission checks: plasmashell gets kde_lockscreen_overlay_v1, the keyboard shows
#   mouse   the keyboard clicked, flipped, hidden and shown again while locked: the password box keeps the focus, no
#           setting is written
#   slow    a pretend controller (pad.py) through the real daemon, the pointer resting where the keyboard comes up, a
#           letter after longer than KDE's prompt lasts by itself: it's still there, and Menu unlocks
#   dpad    the D-pad wakes the prompt and the keyboard; Menu with nothing typed isn't a failed login; a wrong password,
#           then the right one
#   stick   the stick alone: its first push brings the keyboard, then it walks the keys
#   other   the pointer on the second screen: the keyboard comes up there; B hides it, the stick is the pointer again
#   tools/nested/test-osk-lock.sh [OUT_DIR]      (copies the logs and shots there)
#   ATOM_NESTED_QML / ATOM_NESTED_PLUGINS: a staged Atom.Native / atom_glass.so. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
python3 "$here/lock-data.py" "$t" "$main" monument || exit 2
panel() {   # panel containment $1 on screen $2, applets from $1*10
    local c=$1 s=$2 a=$(( $1 * 10 ))
    printf '[Containments][%s]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=%s\nlocation=4\nplugin=org.kde.panel\nwallpaperplugin=org.kde.image\n\n' "$c" "$s"
    printf '[Containments][%s][Applets][%s]\nimmutability=1\nplugin=%s\n\n' "$c" $((a+1)) com.atom.test.islanda "$c" $((a+2)) com.viviatech.shell
    printf '[Containments][%s][General]\nAppletOrder=%s;%s\n\n' "$c" $((a+1)) $((a+2))
}
desk() {
    printf '[Containments][%s]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=%s\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n\n' "$1" "$2"
}
{ panel 1 0; panel 2 1; desk 3 0; desk 4 1; } > "$t/appletsrc"

cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
mkdir -p "$N/data/plasma/wallpapers"; ln -sfn "$REPO/wallpapers/com.viviatech.lock" "$N/data/plasma/wallpapers/com.viviatech.lock"
printf '[Daemon]\nAutolock=false\nTimeout=0\n\n[Greeter]\nWallpaperPlugin=com.viviatech.lock\n\n[Greeter][LnF][General]\nhideClockWhenIdle=true\n\n[Greeter][Wallpaper][com.viviatech.lock][General]\nFolder=file://%s/monument/\n' "$T" > "$N/config/kscreenlockerrc"
start_plasma 6
post() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post pad "$1" >/dev/null; }
key() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Peek padKeyboard | python3 -c 'import json,sys; r = json.load(sys.stdin); print(r["x"] + r["width"] // 2, r["y"] + int(r["height"] * 0.55))'; }
lock() { mark "locked"; qdbus6 org.freedesktop.ScreenSaver /ScreenSaver org.freedesktop.ScreenSaver.Lock; sleep 2.2; }
is() {      # NAME: what the daemon says, and whether it's still locked
    echo "$1 active=$(qdbus6 org.freedesktop.ScreenSaver /ScreenSaver org.freedesktop.ScreenSaver.GetActive)" \
        "$(python3 "$REPO/bin/pad.py" status | python3 -c 'import json,sys; s = json.load(sys.stdin); print("locked=%s osk=%s screen=%s last=%s" % (s["locked"], s["osk"], s["screen"], s["last"]))')" >> "$N/out/steps.log"
}
case $ATOM_NESTED_ID in perms|mouse) ;; *)
    # the daemon, with a controller of this session's and what it presses going to this KWin
    mkfifo "$N/keys" "$N/pad"
    tee "$N/out/keys.log" < "$N/keys" | "$F" stream > "$N/out/fakein.log" 2>&1 &
    ATOM_PAD_TEST="$N/keys" python3 -u "$REPO/bin/pad.py" run > "$N/out/pad.log" 2>&1 & daemon=$!
    python3 "$REPO/tools/nested/pad.py" - < "$N/pad" > "$N/out/testpad.log" 2>&1 &
    exec 7> "$N/pad"
    post '{"dry":false}'
    sleep 2;;
esac
pad() { echo "$*" >&7; }
r="up left left left south" five="up south"          # (from the key it starts on; the password is "r5")
case $ATOM_NESTED_ID in
perms)
    lock; shot before
    post '{"osk":"show","screen":"Virtual-0","locked":true}'; sleep 1.2; shot shown
    kill -0 $PLASMA_PID 2>/dev/null && mark "alive";;
mouse)
    post '{"osk":"show","screen":"Virtual-0","locked":false}'; sleep 1; post '{"osk":"hide","locked":false}'; sleep 1
    lock; $F move 801 450 wait 40 move 800 450 wait 600; shot before
    post '{"osk":"show","screen":"Virtual-0","locked":true}'; sleep 1.2; shot shown
    mark "click"; $F move $(key) click wait 400; $F key 30 wait 300; shot typed
    mark "flip"; post '{"osk":"flip"}'; sleep 1.2
    post '{"osk":"hide","locked":true}'; sleep 1
    mark "again"; post '{"osk":"show","screen":"Virtual-0","locked":true}'; sleep 1.2; shot again; $F move $(key) click wait 400
    kill -0 $PLASMA_PID 2>/dev/null && mark "alive";;
slow)
    lock; $F move 800 750 wait 100; pad north; sleep 1.6; is shown
    pad $r; sleep 3.4; shot fresh; sleep 8.5; shot late; pad $five; sleep 1.6; pad start; sleep 2; is end;;
dpad)
    lock; pad down; sleep 1.6; is shown; pad start; sleep 1; cp "$N/out/pam.log" "$N/out/empty.log" 2>/dev/null
    pad south start; sleep 2.6; is wrong; pad $r; sleep 3.4; pad $five; sleep 1.5; pad start; sleep 2; is end;;
stick)
    lock; pad stick-up; sleep 1.6; is shown
    pad stick-up stick-left stick-left stick-left south stick-up south; sleep 4.6; pad start; sleep 2; is end;;
other)
    lock; $F move 2400 300 wait 200; pad north; sleep 1.6; is shown; shot shown; pad east; sleep 0.8; is hidden
    pad stick-left; sleep 0.8; is pointer; pad north; sleep 1.5; pad $r $five; sleep 4; pad start; sleep 2; is end;;
esac
[ -n "${daemon:-}" ] && { exec 7>&-; kill $daemon; sleep 0.3; }
stop_plasma
I
chmod +x "$t/inner.sh"
runs="perms mouse slow dpad stick other"
for s in $runs; do
    while [ "$(jobs -rp | wc -l)" -ge "${ATOM_NESTED_JOBS:-6}" ]; do sleep 0.3; done     # (ATOM_NESTED_JOBS=2: two at a time)
    T="$t" ATOM_NESTED_LOCK=1 ATOM_NESTED_LOCK_PASSWORD=r5 ATOM_NESTED_OUTPUTS=2 ATOM_NESTED_ID=$s \
        ATOM_NESTED_PERMS=$([ $s = perms ] && echo 1) "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 60 > "$t/$s.N" 2>&1 &
done
wait

fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
check() { if grep -qE -- "$2" "$3" 2>/dev/null; then ok "$1"; else bad "$1"; fi; }
of() { echo "$(tail -1 "$t/$1.N")/out"; }
changed() {     # NAME A B: at least 8% of the picture did
    python3 - "$2" "$3" <<'P' && ok "$1" || bad "$1"
import sys
from PIL import Image, ImageChops
a, b = (Image.open(p).convert("RGB").crop((0, 0, 1600, 900)) for p in sys.argv[1:])
h = ImageChops.difference(a, b).convert("L").histogram()
sys.exit(sum(h[8:]) < 0.08 * sum(h))
P
}
p=$(of perms) m=$(of mouse)
check "KWin lets plasmashell above the lock screen" 'keyboard window shown on Virtual-0 lockOverlay true' "$p/plasmashell.log"
changed "...and the keyboard shows there" "$p/before.png" "$p/shown.png"
changed "over the prompt too" "$m/before.png" "$m/shown.png"
changed "...and again after it was hidden" "$m/before.png" "$m/again.png"
part() { sed -n "/ATOM ## $1/,/ATOM ## $2/p" "$m/plasmashell.log" > "$t/part"; }
part click flip; check "a click on a key types it" 'ATOM pad key [0-9]+ [0-9]+' "$t/part"
part again alive; check "...and after it was hidden" 'ATOM pad key [0-9]+ [0-9]+' "$t/part"
part locked alive; grep -q 'ATOM pad keyboard kept' "$t/part" && bad "no setting is written while locked" || ok "no setting is written while locked"
check "plasmashell stands (perms)" 'ATOM ## alive' "$p/plasmashell.log"
check "plasmashell stands (mouse)" 'ATOM ## alive' "$m/plasmashell.log"
for s in slow dpad stick other; do
    o=$(of $s)
    check "$s: the keyboard comes up"  '^shown active=true locked=True osk=True' "$o/steps.log"
    check "$s: the password unlocks"   '^end active=false locked=False osk=False' "$o/steps.log"
    check "$s: ...the right one"       '^right' "$o/pam.log"
done
# (the prompt 8.5 s later: as it was, but for the text cursor and the clock)
python3 - "$(of slow)/fresh.png" "$(of slow)/late.png" <<'P' && ok "slow: the prompt doesn't fade away" || bad "slow: the prompt doesn't fade away"
import sys
from PIL import Image, ImageChops
a, b = (Image.open(p).convert("RGB").crop((500, 250, 1100, 560)) for p in sys.argv[1:])
h = ImageChops.difference(a, b).convert("L").histogram()
sys.exit(sum(h[16:]) > 0.01 * sum(h))
P
[ -s "$(of dpad)/empty.log" ] && bad "dpad: nothing typed is no failed login" || ok "dpad: nothing typed is no failed login"
check "dpad: a wrong password keeps it locked, the keyboard there" '^wrong active=true locked=True osk=True' "$(of dpad)/steps.log"
check "other: on the pointer's screen"        '^shown .* screen=Virtual-1' "$(of other)/steps.log"
check "other: B hides it"                     '^hidden active=true locked=True osk=False' "$(of other)/steps.log"
check "other: then the stick is the pointer"  '^pointer .* osk=False .* last=pointer' "$(of other)/steps.log"
errs=$(for s in $runs; do grep -hE "Keyboard|Pad|Atom|LockScreen|invalid_surface_state|Traceback" "$(of $s)"/{plasmashell,kwin,pad}.log 2>/dev/null; done \
       | grep -E "Error|error:|Cannot|Unable|not a type|is not defined|Invalid property|invalid_surface_state|Traceback" | sort -u | head -20)
[ -n "$errs" ] && { bad "no errors"; echo "$errs"; } || ok "no errors"
if [ -n "$copy_to" ]; then
    for s in $runs; do mkdir -p "$copy_to/$s"; cp "$(of $s)"/* "$copy_to/$s"/ 2>/dev/null; done
    echo "logs and shots: $copy_to"
fi
exit $fail
