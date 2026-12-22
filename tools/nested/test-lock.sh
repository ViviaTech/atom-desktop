#!/bin/bash
# Atom's lock screen in Plasma's own greeter (kscreenlocker_greet --testing, which locks nothing) on two screens of a
# nested KWin: each face comes up, makes room for Plasma's prompt at a touch on that screen alone, and comes back; and
# what must never keep anybody out: a face, data or a picture that's broken or gone, and a greeter without the graphics
# card, all leave a greeter that stands with its prompt.
#   tools/nested/test-lock.sh [OUT_DIR]      (copies the log and shots there too)
# No password is typed: the test's greeter asks the real PAM.
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
copy_to=${1:-}
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
# the data as atom/lock.py makes it, for the nested screens, in a folder of the test's
python3 - "$repo" "$t" "$main" <<'P' || exit 2
import json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from atom import lock
t, pal = Path(sys.argv[2]), json.load(open(sys.argv[3]))
lock.CACHE = t / "cache"
for face in lock.ORDER:
    lock.DATA, lock.WEATHER = t / face / "Data.qml", t / face / "Weather.qml"
    ss = {}
    for n in ("Virtual-0", "Virtual-1"):
        s = {"name": n, "image": pal["_wallpaper"], "w": 1600, "h": 900, "display": {"scale": 1.0}}
        ss[n] = dict(lock.screen_data(s, dict(pal, _wallFit=None), {"lock": {"face": face, "depth": False}}), debug=True)
    lock.write_data(ss, "Virtual-0", {"lock": {"face": face, "depth": False}})
    lock.write_weather({"now": {"temp": 16, "code": 2}, "updated": 4e9})
good = (t / "monument/Data.qml").read_text()
def broken(name, text):
    (t / name).mkdir()
    (t / name / "Data.qml").write_text(text)
broken("no-face", good.replace("faces/monument/Face.qml", "faces/none/Face.qml"))
(t / "Bad.qml").write_text("import QtQuick\nItem { property int x: nothing( }\n")
broken("bad-face", good.replace(good.split('"url": "')[1].split('"')[0], (t / "Bad.qml").as_uri()))
broken("bad-data", good[:len(good) // 2])
broken("no-picture", good.replace(Path(pal["_wallpaper"]).name, "gone.jpg"))
(t / "no-data").mkdir()
P
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
export LANG=C.UTF-8
mkdir -p "$N/data/plasma/wallpapers"; ln -sfn "$REPO/wallpapers/com.viviatech.lock" "$N/data/plasma/wallpapers/com.viviatech.lock"
greet=$(python3 -c 'import sys; sys.path.insert(0, sys.argv[1]); from atom import lock; print(lock.greeter())' "$REPO")
up() {      # NAME FOLDER [ENV...]: the greeter with that data
    printf '[Greeter]\nWallpaperPlugin=com.viviatech.lock\n\n[Greeter][LnF][General]\nhideClockWhenIdle=true\n\n[Greeter][Wallpaper][com.viviatech.lock][General]\nFolder=file://%s/\n' "$T/$2" > "$N/config/kscreenlockerrc"
    echo "## $1" >> "$L"
    env "${@:3}" "$greet" --testing >> "$L" 2>&1 & G=$!
    sleep 4
}
down() { kill -0 $G 2>/dev/null && echo "## $1 stands" >> "$L"; kill $G 2>/dev/null; wait $G 2>/dev/null; sleep 0.5; }
$F move 800 450 wait 100
for f in monument still orbit; do
    up $f $f; shot $f
    $F move 820 460 wait 60 move 840 470 wait 1600; shot $f-touched
    [ $f = monument ] && { sleep 14; shot $f-again; }
    down $f
done
for b in no-face bad-face bad-data no-data no-picture; do
    up $b $b; shot $b
    $F move 700 460 wait 60 move 720 470 wait 1500; shot $b-touched
    down $b
done
up software monument QT_QUICK_BACKEND=software; shot software
$F move 640 460 wait 60 move 650 470 wait 1500; shot software-touched
down software
I
chmod +x "$t/inner.sh"
N=$(T="$t" ATOM_NESTED_OUTPUTS=2 "$here/run.sh" "$t/inner.sh" 150 | tail -1)
L="$N/out/plasmashell.log"
fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
part() { sed -n "/^## $1\$/,/^## $1 stands\$/p" "$L"; }
for f in monument still orbit; do
    p=$(part $f)
    [ "$(grep -c "ATOM lock $f Virtual-[01] there" <<< "$p")" = 2 ] && ok "$f comes up on both screens" || bad "$f comes up on both screens"
    grep -q "ATOM lock $f Virtual-0 prompt" <<< "$p" && ok "$f makes room for the prompt" || bad "$f makes room for the prompt"
    grep -q "ATOM lock $f Virtual-1 prompt" <<< "$p" && bad "$f stays on the other screen" || ok "$f stays on the other screen"
done
grep -q "ATOM lock monument Virtual-0 away" <<< "$(part monument)" && ok "it comes back when nobody's there" || bad "it comes back when nobody's there"
for b in monument still orbit no-face bad-face bad-data no-data no-picture software; do
    grep -q "^## $b stands" "$L" && ok "the greeter stands: $b" || bad "the greeter stands: $b"
done
errs=$(grep -E "AtomLock|viviatech.lock" "$L" | grep -E "rror|Cannot|Unable|not a type|is not defined|[Bb]inding loop" | grep -vE "none/Face|Bad.qml|Data.qml|Weather.qml|gone.jpg" | sort -u | head)
[ -n "$errs" ] && { bad "no QML errors of ours"; echo "$errs"; } || ok "no QML errors of ours"
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
exit $fail
