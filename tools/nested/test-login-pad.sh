#!/bin/bash
# Signing in with a controller (bin/login-pad.py) on KDE's real login screen: plasma-login-greeter in its own test mode, where
# signing in is only a line in its log (the password is "mypassword"; no PAM), with a logind of the test's (logind.py). What runs
# is what `boot.py login-keyboard` installs, in a folder of the test's. Eight nested sessions side by side (run.sh's
# ATOM_NESTED_LOCK; ATOM_NESTED_JOBS=2: two at a time; ATOM_NESTED_RUNS="dpad away": only those):
#   dpad     the D-pad wakes it; Menu with nothing typed is no attempt; a wrong password, then the right one; a second controller
#            deletes a letter, and is pulled out while it walks the keys
#   stick    the stick alone: its first push brings the keyboard, then it walks; B puts it away, the stick is the pointer and
#            A a click; B again does nothing
#   other    the pointer on the second screen: the keyboard comes up there; the prompt is still there 13 s later; a
#            key is clicked
#   accents  a Portuguese keyboard: Shift, AltGr and a dead key type what they would on a real one, a dead key also with its
#            letter 9 s later
#   away     another session comes in front: nothing of it is left; back again, it works; a real keyboard signs in with it up
#   broken   its window can't start: the stick is the pointer, a real keyboard signs in
#   silent   its window starts and never answers: the same
#   desk     not the login screen but the desktop's own (bin/pad.py): it lets go too while another session is in front
#   tools/nested/test-login-pad.sh [OUT_DIR]      (copies the logs and shots there). Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
copy_to=${1:-}
[ -x /usr/lib/plasma-login-greeter ] || { echo "skip: no plasma-login-greeter here"; exit 0; }
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

# what it installs, in $1; and the D-pad's way over the keys for each text given, a line each, from where the focus starts
cat > "$t/files.py" <<'P'
import subprocess
import sys
from pathlib import Path
from atom import boot
root = Path(sys.argv[1])
stage = root.with_name("stage")
boot.stage_login_keyboard(stage)
for cmd in boot.login_keyboard_steps(root=root, stage=stage):
    subprocess.run(cmd, check=True)
P
cat > "$t/walk.py" <<'P'
import importlib.util
import sys
spec = importlib.util.spec_from_file_location("login", sys.argv[1] + "/bin/login-pad.py")
login = importlib.util.module_from_spec(spec)
spec.loader.exec_module(login)
b = login.Board(login.Keymap(sys.argv[2]))
for text in sys.argv[3:]:
    out = []
    for ch in text:
        r, c = next((r, c) for r, row in enumerate(b.rows) for c, k in enumerate(row) if k["t"] == "char" and ch in k["l"][:1])
        while b.r != r:
            out.append("down" if r > b.r else "up")
            b.move(0, 1 if r > b.r else -1)
        n = len(b.rows[r])
        right = (c - b.c) % n <= n // 2
        while b.c != c:
            out.append("right" if right else "left")
            b.move(1 if right else -1, 0)
        out.append("south")
    print(*out)
P
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
me=${ATOM_NESTED_ID#login-}
export QT_QPA_PLATFORMTHEME=kde
dir=$N/root/usr/local/lib/atom-plasma/login
PYTHONPATH="$REPO" python3 "$T/files.py" "$N/root"
[ $me = broken ] && echo "Window {" > "$dir/qml/AtomLogin/Keyboard.qml"
[ $me = silent ] && printf 'import QtQml\nQtObject {}\n' > "$dir/qml/AtomLogin/Keyboard.qml"
mkfifo "$N"/{keys,pad,pad2,seat}
dbus-daemon --config-file="$N/session.conf" --address="unix:path=$N/no-system-bus" --nofork > "$N/out/bus.log" 2>&1 & bus=$!
sleep 0.4
python3 "$REPO/tools/nested/logind.py" < "$N/seat" > "$N/out/logind.log" 2>&1 & seat=$!
exec 8> "$N/seat"
[ $me = desk ] || { /usr/lib/plasma-login-greeter --test > "$N/out/greeter.log" 2>&1 & greeter=$!; }
sleep 2
exec 6<> "$N/keys"         # (its reader stays when the program lets go of it)
tee "$N/out/keys.log" < "$N/keys" | "$F" stream > "$N/out/fakein.log" 2>&1 &
cd /
run=(-I -B "$dir/bin/login-pad.py"); [ $me = desk ] && run=(-B "$REPO/bin/pad.py")
ATOM_PAD_TEST="$N/keys" /usr/bin/python3 "${run[@]}" run > "$N/out/pad.log" 2>&1 6>&- & login=$!
python3 "$REPO/tools/nested/pad.py" - < "$N/pad" > "$N/out/testpad.log" 2>&1 &
exec 7> "$N/pad"
sleep 3.4
lines=0
pad() { echo "$*" >&7; lines=$((lines + 1)); }
calm() { until [ "$(grep -c done "$N/out/testpad.log")" -ge $lines ]; do sleep 0.1; done; sleep "${1:-0.4}"; }     # it has pressed it all
sent() { wc -l < "$N/out/keys.log"; }
walk() { python3 "$T/walk.py" "$REPO" "$@"; }
note() { echo "$*" >> "$N/out/steps.log"; }
has() {     # NAME: what's left of it: its window, controllers and keys
    note "$1 window=$(pgrep -c -P $login qml6) keys=$(ls -l /proc/$login/fd | grep -c "$N/keys") pads=$(ls -l /proc/$login/fd | grep -c /dev/input/event) sent=$(sent)"
}
real() { for k in 50 21 25 30 31 31 17 24 19 32 28; do $F key $k wait 40; done; }         # "mypassword", Enter: a real keyboard
has start
case $me in
dpad)
    shot before; pad down; sleep 1.6; shot shown; has shown
    pad start; sleep 0.8; note "attempts=$(grep -c 'Login ' "$N/out/greeter.log")"
    mapfile -t ways < <(walk us asd; walk us mypassword)
    pad gap:50 ${ways[0]}; calm
    python3 "$REPO/tools/nested/pad.py" - < "$N/pad2" > "$N/out/testpad2.log" 2>&1 & second=$!
    exec 9> "$N/pad2"; sleep 2; has two
    echo "west hold:4000 right" >&9; sleep 1.6; kill -9 $second; exec 9>&-; sleep 1.2; has one
    # (it walked some way before it was pulled out: put away and brought back, the focus starts over)
    pad start wait:1200 east wait:300 down wait:300; calm; shot wrong
    pad ${ways[1]}; calm; shot typed; pad start; sleep 1;;
stick)
    pad stick-up; sleep 1.6; has shown
    pad $(walk us my | sed -E 's/\b(up|down|left|right)\b/stick-\1/g'); calm; shot typed
    pad east; sleep 0.8; has hidden; pad east; sleep 0.8; has again
    shot hidden; pad hold:500 stick-left south; sleep 1.6; cp "$N/out/keys.log" "$N/out/moved.log";;
other)
    $F move 2400 300 wait 200; pad north; sleep 1.6; shot shown; pad right; sleep 12.6; shot late
    # "k" by controller, "h" with the pointer on the key itself, and the password box still has the focus
    pad right south; calm; $F move 2401 722 wait 60 move 2400 722 wait 200 click wait 200; sleep 0.6; shot typed; pad start; sleep 1;;
accents)
    # "ã" (a dead key, then a), "ã" again (its a after more than the prompt lasts), "A" (Shift), "@" (AltGr and 2)
    pad down; sleep 1.6; pad gap:50 $(walk pt '~a')
    mapfile -t ways < <(walk pt '~' a); pad east wait:300 down wait:600 ${ways[0]} wait:9000 ${ways[1]}
    pad east wait:300 down wait:600 lt $(walk pt a) east wait:300 down wait:600 rt $(walk pt 2); calm; shot typed; pad start; sleep 1;;
away)
    pad down; sleep 1.6; has shown; echo other >&8; sleep 1; has away; shot away
    pad right south; sleep 1; has there
    echo ours >&8; sleep 2.6; has back; pad down; sleep 1.4; shot back; pad south; sleep 0.6; pad west; sleep 0.6; real; sleep 0.6;;
broken|silent)
    sleep 2; has given-up; pad down; sleep 0.8; pad hold:500 stick-left; sleep 1.2; real; sleep 0.6;;
desk)
    pad down; sleep 0.6; has here; echo other >&8; sleep 0.8; has away; pad down south; sleep 1.2; has there
    echo ours >&8; sleep 0.8; has back; pad down; sleep 0.8; has typed;;
esac
exec 7>&- 6>&-; kill $login 2>/dev/null; sleep 0.3; kill ${greeter:-} $seat $bus 2>/dev/null; sleep 0.2
I
chmod +x "$t/inner.sh"
runs=${ATOM_NESTED_RUNS:-dpad stick other accents away broken silent desk}
for s in $runs; do
    while [ "$(jobs -rp | wc -l)" -ge "${ATOM_NESTED_JOBS:-8}" ]; do sleep 0.3; done
    T="$t" ATOM_NESTED_LOCK=1 ATOM_NESTED_OUTPUTS=2 ATOM_NESTED_ID=login-$s \
        XKB_DEFAULT_LAYOUT=$([ $s = accents ] && echo pt || echo us) "$here/run.sh" "$t/inner.sh" 75 > "$t/$s.N" 2>&1 &
done
wait

fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
check() { if grep -qE -- "$2" "$3" 2>/dev/null; then ok "$1"; else bad "$1"; fi; }
none() { if [ -e "$3" ] && ! grep -qE -- "$2" "$3"; then ok "$1"; else bad "$1"; fi; }
equal() { if [ -n "$2" ] && [ "$2" = "$3" ]; then ok "$1"; else bad "$1 ($2, $3)"; fi; }
of() { echo "$(tail -1 "$t/$1.N")/out"; }
sent() { sed -nE "s/^$1 .* sent=//p" "$o/steps.log"; }     # how many events had gone out at that step
changed() {     # A B "X0 Y0 X1 Y1": how much of that part of the picture did, in thousandths (a text cursor: under 10)
    python3 - "$1" "$2" $3 <<'P'
import sys
from PIL import Image, ImageChops
box = tuple(int(n) for n in sys.argv[3:])
a, b = (Image.open(p).convert("RGB").crop(box) for p in sys.argv[1:3])
h = ImageChops.difference(a, b).convert("L").histogram()
print(1000 * sum(h[16:]) // sum(h))
P
}
same() { local c; c=$(changed "$2" "$3" "$4"); [ "${c:-1000}" -lt 10 ] && ok "$1" || bad "$1 ($c)"; }
differs() { local c; c=$(changed "$2" "$3" "$4"); [ "${c:-0}" -ge 100 ] && ok "$1" || bad "$1 ($c)"; }
prompt="640 300 960 550" keyboard="330 595 1270 880" prompt2="2240 300 2560 550" keyboard2="1930 595 2870 880"      # (2: the second screen's)
for s in $runs; do
    o=$(of $s)
    check "$s: it finds the controller" '^start .* keys=[1-9][0-9]* pads=1' "$o/steps.log"
    case $s in
    dpad)
        differs "dpad: the D-pad brings the keyboard" "$o/before.png" "$o/shown.png" "$keyboard"
        same "dpad: ...under the prompt, not over it" "$o/before.png" "$o/shown.png" "$prompt"
        check "dpad: Menu with nothing typed is no attempt" '^attempts=0' "$o/steps.log"
        check "dpad: a second controller works too" '^two .*pads=2' "$o/steps.log"
        check "dpad: ...pulled out, the first one goes on" '^one window=1 .*pads=1' "$o/steps.log"
        check "dpad: a wrong password (a letter of it deleted)" '^Login failure .* password "as"' "$o/greeter.log"
        check "dpad: then the right one" '^Login success .* password "mypassword"' "$o/greeter.log"
        equal "dpad: no other attempt" 2 "$(grep -c '^Login ' "$o/greeter.log")";;
    stick)
        check "stick: its first push brings the keyboard" 'the keyboard is up' "$o/pad.log"
        equal "stick: it walks to the letters" "1 50 1,1 21 1," "$(grep -E '^1 [0-9]+ 1$' "$o/moved.log" | grep -vE '^1 (125|272) ' | tr '\n' ',')"
        differs "stick: B puts it away" "$o/typed.png" "$o/hidden.png" "$keyboard"
        equal "stick: ...and again does nothing" "$(sent hidden)" "$(sent again)"
        check "stick: then it's the pointer" '^2 0 -[0-9]+$' "$o/moved.log"
        check "stick: ...and A a click" '^1 272 1$' "$o/moved.log"
        none "stick: that signs nobody in" '^Login (success|failure)' "$o/greeter.log";;
    other)
        check "other: the keyboard is on the pointer's screen" 'the keyboard is up on Virtual-1' "$o/pad.log"
        same "other: ...and not on the first" "$o/shown.png" "$o/late.png" "$keyboard"
        same "other: the prompt is still there 13 s later" "$o/shown.png" "$o/late.png" "$prompt2"
        check "other: a key clicked with the pointer types too" 'password "kh"' "$o/greeter.log";;
    accents)
        check "accents: dead keys, Shift and AltGr as on a real keyboard" 'password "ããA@"' "$o/greeter.log";;
    away)
        check "away: another session in front: nothing of it is left" '^away window=0 keys=0 pads=0' "$o/steps.log"
        equal "away: ...and nothing is typed there" "$(sent away)" "$(sent there)"
        check "away: back again, so is it" '^back window=1 keys=[1-9][0-9]* pads=1' "$o/steps.log"
        differs "away: ...and its keyboard" "$o/away.png" "$o/back.png" "$keyboard"
        check "away: a real keyboard signs in with it up" '^Login success .* password "mypassword"' "$o/greeter.log";;
    broken|silent)
        check "$s: the stick is the pointer" '^2 0 -[0-9]+$' "$o/keys.log"
        none "$s: no key is typed blind" '^1 [0-9]+ 1$' "$o/keys.log"
        check "$s: a real keyboard signs in" '^Login success .* password "mypassword"' "$o/greeter.log";;
    desk)
        check "desk: another session in front: the controller is let go of" '^away .*pads=0' "$o/steps.log"
        equal "desk: ...and nothing is typed there" "$(sent away)" "$(sent there)"
        check "desk: back again, so is it" '^back .*pads=1' "$o/steps.log"
        [ "$(sent typed)" -gt "$(sent back)" ] && ok "desk: ...and it types" || bad "desk: ...and it types";;
    esac
done
errs=$(for s in $runs; do grep -hE "Traceback|Error|\.qml|not without|no keyboard|no virtual" "$(of $s)/pad.log" | sed "s/^/$s: /"; done | grep -vE "^broken: .*\.qml" | sort -u | head -20)
[ -n "$errs" ] && { bad "no errors"; echo "$errs"; } || ok "no errors"
[ "$fail" = 0 ] || for s in $runs; do echo "-- $s"; cat "$(of $s)/steps.log"; done
if [ -n "$copy_to" ]; then
    for s in $runs; do mkdir -p "$copy_to/$s"; cp "$(of $s)"/* "$copy_to/$s"/ 2>/dev/null; done
    echo "logs and shots: $copy_to"
fi
exit $fail
