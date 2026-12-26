#!/bin/bash
# The volume and brightness pop-up and the window switcher (nested Plasma): KDE's calls for its own pop-up make Atom's, where it was asked
# to stand, and it goes by itself; switched off nothing shows; a call Atom doesn't know is still answered by KDE's object. Alt+Tab
# is drawn by the switcher that was chosen (its picture is another than KDE's) and ends on the window that was picked. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export WALLS="$t/walls"; mkdir -p "$WALLS"; python3 -c "from PIL import Image; import sys; Image.new('RGB', (64, 36), '#203040').save(sys.argv[1])" "$WALLS/night.png"
export ATOM_NESTED_LOCK=1 ATOM_NESTED_KEYS=1 ATOM_NESTED_ID="${ATOM_NESTED_ID:-announce}"     # (what it writes stays inside)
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
plugin=com.viviatech.shell

[Containments][1][General]
AppletOrder=2;3
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/home.sh"
own_home                                        # (the pop-up's switch and the switcher are KDE's settings)
mkdir -p "$N/data/kwin/tabbox"
for s in atom_cards atom_names; do ln -sfn "$REPO/kwin/$s" "$N/data/kwin/tabbox/$s"; done
start_plasma 7
for i in $(seq 30); do grep -q "island a at" "$L" && break; sleep 0.3; done
ask() { python3 -B -c "
import sys; sys.path.insert(0, '$REPO')
from atom import kwinscript
print(kwinscript.run(sys.argv[1], answer=True, timeout=5))" "$1"; }
osd() { busctl --user call org.kde.plasmashell /org/kde/osdService org.kde.osdService "$@" >> "$N/out/bus.log" 2>&1; }
# the plate's middle, in hundredths of the screen (- : there's none)
at() { echo "$1 $(ask 'const w = workspace.windowList().find(w => w.pid === '$PLASMA_PID' && !w.desktopWindow && w.width > 100 && w.width < 700 && w.height < 260 && w.y + w.height < 899 && w.resourceClass.length >= 0 && w.layer > 3);
    answer(w ? Math.round((w.x + w.width / 2) / 16) + " " + Math.round((w.y + w.height / 2) / 9) : "-")')" >> "$N/out/state.log"; }
osd volumeChanged ii 55 100; sleep 0.6; at bottom; shot bottom
sleep 3; at gone
R set osd.place side; osd brightnessChanged i 70; sleep 0.6; at side; shot side
R set osd.place top; osd showText ss input-gamepad "No game in front"; sleep 0.6; at top
sleep 3.4; R set osd.on false; sleep 0.6; osd volumeChanged ii 20 100; sleep 0.6; at off
R set osd.on true
busctl --user introspect org.kde.plasmashell /org/kde/osdService org.kde.osdService > "$N/out/calls.txt" 2>&1

R set switcher.shows cards; sleep 0.6
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & one=$!
sleep 1.5; qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & two=$!
sleep 1.5
front() { echo "$1 $(ask "answer(workspace.activeWindow && workspace.activeWindow.pid === $one ? 'one' : workspace.activeWindow && workspace.activeWindow.pid === $two ? 'two' : '-')")" >> "$N/out/state.log"; }
tab() { $F keydown 56 wait 80 key 15 wait 1600 keyup 56 wait 200 & f=$!; sleep 1.2; shot "$1"; wait $f; sleep 0.3; }
front before; tab cards; front cards
R set switcher.shows names; sleep 0.6; tab names; front names
R set switcher.shows kde; sleep 0.6; tab kde
echo "all" >> "$N/out/state.log"
kill $one $two; stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 90 | tail -1)
L="$N/out/plasmashell.log" fail=0
near() {    # what $1 said of the plate is about $2 $3 (hundredths of the screen)
    if awk -v n="$1" -v x="$2" -v y="$3" '$1 == n && $2 != "-" && ($2 - x) ^ 2 < 40 && ($3 - y) ^ 2 < 60 { ok = 1 } END { exit !ok }' "$N/out/state.log"; then echo "ok   it stands at the $1"
    else echo "FAIL it stands at the $1: $(grep "^$1 " "$N/out/state.log")"; fail=1; fi
}
is() { if grep -qxF -- "$2" "$N/out/state.log"; then echo "ok   $1"; else echo "FAIL $1: $(grep "^${2%% *} " "$N/out/state.log")"; fail=1; fi; }
near bottom 50 86; near side 89 50; near top 50 11
is "it goes by itself" "gone -"
is "switched off nothing shows" "off -"
grep -q volumeChanged "$N/out/calls.txt" || { echo "FAIL the service can't be looked at"; fail=1; }
grep -vq "^$" "$N/out/bus.log" && { echo "FAIL a call was refused: $(head -3 "$N/out/bus.log")"; fail=1; }
is "the last window is in front" "before two"
is "Alt+Tab goes to the one before, as cards" "cards one"
is "and back, as names" "names two"
python3 - "$N/out" <<'PY' || fail=1
import sys
from PIL import Image, ImageChops, ImageStat
at = {n: Image.open(f"{sys.argv[1]}/{n}.png").convert("RGB").crop((300, 200, 1300, 700)) for n in ("cards", "names", "kde")}
like = [(a, b) for a, b in (("cards", "kde"), ("names", "kde"), ("cards", "names")) if sum(ImageStat.Stat(ImageChops.difference(at[a], at[b])).mean) < 12]
print("FAIL these look the same: " + str(like) if like else "ok   each switcher looks its own way")
sys.exit(bool(like))
PY
grep "^exit [1-9]" "$N/out/rice.log" && { echo "FAIL a command of Atom's"; fail=1; }
errs=$(grep -hE "Announce|Osd|atom_cards|atom_names|tabbox" "$L" "$N/out/kwin.log" | grep -E "Error|Cannot|Unable|not a type|is not defined|Binding loop|Invalid property|Failed|Could not" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
