#!/bin/bash
# Signing in with a controller (bin/login-pad.py) on KDE's real login screen: plasma-login-greeter in its own test mode, where
# signing in is only a line in its log (the password is "mypassword"; no PAM), with a logind of the test's (logind.py). What runs
# is what `boot.py login` installs, in a folder of the test's. Six nested sessions side by side (run.sh's ATOM_NESTED_LOCK):
#   dpad     the D-pad wakes it; Menu with nothing typed is no attempt; a wrong password, then the right one; a second controller
#            deletes a letter, and is pulled out while it walks the keys
#   stick    the stick alone: its first push brings the keyboard, then it walks; B puts it away, the stick is the pointer and
#            A a click; B again does nothing
#   other    the pointer on the second screen: the keyboard comes up there; the prompt is still there 13 s later
#   accents  a Portuguese keyboard: Shift, AltGr and a dead key type what they would on a real one
#   away     another session comes in front: nothing of it is left; back again, it works; a real keyboard signs in with it up
#   broken   its window can't start: the stick is the pointer, a real keyboard signs in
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
for p, text in boot.login_files().items():
    f = stage / p.relative_to("/")
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(text)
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
mkfifo "$N"/{keys,pad,pad2,seat}
dbus-daemon --config-file="$N/session.conf" --address="unix:path=$N/no-system-bus" --nofork > "$N/out/bus.log" 2>&1 & bus=$!
sleep 0.4
python3 "$REPO/tools/nested/logind.py" < "$N/seat" > "$N/out/logind.log" 2>&1 & seat=$!
exec 8> "$N/seat"
/usr/lib/plasma-login-greeter --test > "$N/out/greeter.log" 2>&1 & greeter=$!
sleep 2
exec 6<> "$N/keys"         # (its reader stays when the program lets go of it)
tee "$N/out/keys.log" < "$N/keys" | "$F" stream > "$N/out/fakein.log" 2>&1 &
cd /
ATOM_PAD_TEST="$N/keys" /usr/bin/python3 -I -B "$dir/bin/login-pad.py" run > "$N/out/pad.log" 2>&1 6>&- & login=$!
python3 "$REPO/tools/nested/pad.py" - < "$N/pad" > "$N/out/testpad.log" 2>&1 &
exec 7> "$N/pad"
sleep 3.4
pad() { echo "$*" >&7; }
calm() { local a=; sleep 0.4; until [ "$a" = "$(wc -l < "$N/out/keys.log")" ]; do a=$(wc -l < "$N/out/keys.log"); sleep 0.5; done; }    # (every press ends)
walk() { python3 "$T/walk.py" "$REPO" "$@"; }
note() { echo "$*" >> "$N/out/steps.log"; }
has() {     # NAME: what's left of it: its window, controllers and keys
    note "$1 window=$(pgrep -c -P $login qml6) keys=$(ls -l /proc/$login/fd | grep -c "$N/keys") pads=$(ls -l /proc/$login/fd | grep -c /dev/input/event)"
}
real() { for k in 50 21 25 30 31 31 17 24 19 32 28; do $F key $k wait 40; done; }         # "mypassword", Enter: a real keyboard
has start
case $me in
dpad)
    shot before; pad down; sleep 1.6; shot shown; has shown
    pad start; sleep 0.8; note "attempts=$(grep -c 'Login ' "$N/out/greeter.log")"
    mapfile -t ways < <(walk us asd; walk us mypassword)
    pad gap:50 ${ways[0]}; calm
    python3 "$REPO/tools/nested/pad.py" - < "$N/pad2" 2>> "$N/out/testpad.log" & second=$!
    exec 9> "$N/pad2"; sleep 2; has two
    echo "west hold:4000 right" >&9; sleep 1.6; kill -9 $second; exec 9>&-; sleep 1.2; has one
    # (it walked some way before it was pulled out: put away and brought back, the focus starts over)
    pad start wait:1200 east wait:300 down wait:300; sleep 2.6; shot wrong
    pad ${ways[1]}; calm; shot typed; pad start; sleep 1;;
stick)
    pad stick-up; sleep 1.6; has shown
    pad $(walk us my | sed -E 's/\b(up|down|left|right)\b/stick-\1/g'); calm; shot typed
    pad east; sleep 0.8; note "hidden $(wc -l < "$N/out/keys.log")"; pad east; sleep 0.8; note "again $(wc -l < "$N/out/keys.log")"
    shot hidden; pad hold:500 stick-left south; sleep 1.6; cp "$N/out/keys.log" "$N/out/moved.log";;
other)
    $F move 2400 300 wait 200; pad north; sleep 1.6; shot shown; pad right; sleep 12.6; shot late; pad right south; sleep 1; shot typed;;
accents)
    # "ã" (a dead key, then a), "A" (Shift), "@" (AltGr and 2)
    pad down; sleep 1.6; pad gap:50 $(walk pt '~a')
    pad east wait:300 down wait:600 lt $(walk pt a) east wait:300 down wait:600 rt $(walk pt 2); sleep 4; calm; shot typed; pad start; sleep 1;;
away)
    pad down; sleep 1.6; has shown; echo other >&8; sleep 1; has away; shot away
    n=$(wc -l < "$N/out/keys.log"); pad right south; sleep 1; note "typed there $(( $(wc -l < "$N/out/keys.log") - n ))"
    echo ours >&8; sleep 2.6; has back; pad down; sleep 1.4; shot back; pad south; sleep 0.6; pad west; sleep 0.6; real; sleep 0.6;;
broken)
    sleep 2; has given-up; pad down; sleep 0.8; pad hold:500 stick-left; sleep 1.2; real; sleep 0.6;;
esac
exec 7>&- 6>&-; kill $login 2>/dev/null; sleep 0.3; kill $greeter $seat $bus 2>/dev/null; sleep 0.2
I
chmod +x "$t/inner.sh"
runs="dpad stick other accents away broken"
for s in $runs; do
    T="$t" ATOM_NESTED_LOCK=1 ATOM_NESTED_OUTPUTS=2 ATOM_NESTED_ID=login-$s \
        XKB_DEFAULT_LAYOUT=$([ $s = accents ] && echo pt || echo us) "$here/run.sh" "$t/inner.sh" 60 > "$t/$s.N" 2>&1 &
done
wait
