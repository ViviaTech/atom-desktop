#!/bin/bash
# What grows with use: the whole bar in a nested Plasma, the same round of everyday things again and again (launcher,
# panels, notifications, windows that come, retitle and go, Glimpse), plasmashell's memory (PSS + swap, MB) after each
# part. The first round fills caches; from the second on a part that keeps adding is a leak.
#   tools/nested/soak.sh [ROUNDS] [PARTS]        PARTS: any of l p n w t g c (launcher panels notify windows
#                                                titles glimpse colours: a new wallpaper and palette);
#                                                h (hotplug: a second screen off and on, needs ATOM_NESTED_OUTPUTS=2)
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
rounds=${1:-5}; parts=${2:-lpnwtgc}
state="$HOME/.local/state/rice"
[ -e "$state/palette-Virtual-0.json" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
trap 'rm -rf "$t"; rm -f "$state/palette-Virtual-0.json" "$state/palette-Virtual-1.json"' EXIT
cp "$main" "$state/palette-Virtual-0.json"
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
source "$here/bar-applets.sh"
bar_applets 0 1 30 "$wall" "preferred://filemanager,applications:org.kde.konsole.desktop,applications:zen.desktop" com.atom.test.probe > "$t/appletsrc"
[ "${ATOM_NESTED_OUTPUTS:-1}" = 2 ] && { cp "$main" "$state/palette-Virtual-1.json"; bar_applets 1 2 31 "$wall" "preferred://filemanager" >> "$t/appletsrc"; }
cat > "$t/titles.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    id: w
    visible: true; width: 500; height: 300; color: "#203040"; property int n: 0
    title: "page " + n
    Timer { interval: 25; running: true; repeat: true; onTriggered: { w.n++; if (w.n > 200) Qt.quit() } }
}
Q
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
start_plasma 10
python3 -B "$REPO/tools/nested/atom_bars.py" "$REPO" "$N" >> "$N/out/app.log" 2>&1
sleep 6
at() { grep -o "ATOM island $1 at [0-9]* [0-9]*" "$L" | tail -1 | awk '{print $5, $6}'; }
mb() { awk '/^(Pss|SwapPss):/ { s += $2 } END { printf "%d", s / 1024 }' "/proc/$PLASMA_PID/smaps_rollup"; }
heap() { awk '/^Private_Dirty:/ { printf "%d", $2 / 1024 }' "/proc/$PLASMA_PID/smaps_rollup"; }
menu() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu >/dev/null 2>&1; }
l() { for i in $(seq 8); do menu; sleep 1.1; $F key 108 wait 120 key 108 wait 120 key 106 wait 200; menu; sleep .9; done; }
p() { local k w; for i in $(seq 4); do for k in calendar control stats claude; do w=$(at $k); [ -n "$w" ] || { echo "no island $k" >> "$N/out/soak.log"; continue; }; $F move $w wait 60 click wait 800 key 1 wait 500; done; done; $F move 700 400 wait 100; }
n() { for i in $(seq 15); do notify-send -a "App $i" -i dialog-information "Card $i" "Something happened, number $i" >/dev/null 2>&1; sleep .15; done; sleep 6; }
w() { for i in $(seq 8); do qml6 "$REPO/tools/nested/app.qml" >/dev/null 2>&1 & local a=$!; sleep .9; kill $a; wait $a 2>/dev/null; done; }
t() { qml6 "$TITLES" >/dev/null 2>&1; }
c() {   # a new wallpaper and its palette, as rice.py does it: each of the machine's screens' in turn
    local f d="$HOME/.local/state/rice"
    for i in 1 2; do for f in $PALETTES; do
        cp "$f" "$d/.soak.$$" && mv "$d/.soak.$$" "$d/palette-Virtual-0.json"
        qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "desktops().forEach(d => { d.currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General']; d.writeConfig('Image', 'file://$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['_wallpaper'])" "$f")') })" >/dev/null
        sleep 2.2
    done; done
}
h() { for i in $(seq 4); do kscreen-doctor output.Virtual-1.disable >/dev/null 2>&1; sleep 2.5; kscreen-doctor output.Virtual-1.enable output.Virtual-1.position.2227,0 >/dev/null 2>&1; sleep 3.5; done; }
g() { qml6 "$REPO/tools/nested/app.qml" >/dev/null 2>&1 & local a=$!; sleep 1.5; for i in $(seq 8); do $F move 60 60 wait 60 move 40 0 wait 400 move 42 20 wait 700 move 700 500 wait 400; done; kill $a; wait $a 2>/dev/null; }
islands=$(grep -o "ATOM island [a-z]* at" "$L" | sort -u | tr '\n' ' ')
echo "islands: $islands" >> "$N/out/soak.log"
echo "start $(mb)" >> "$N/out/soak.log"
for r in $(seq "$ROUNDS"); do
    line="round $r"
    for (( k = 0; k < ${#PARTS}; k++ )); do q=${PARTS:k:1}; $q; sleep 2.5; line="$line $q=$(mb)"; done
    echo "$line dirty=$(heap)" >> "$N/out/soak.log"
done
shot end
stop_plasma
I
chmod +x "$t/inner.sh"
palettes=$(ls "$state"/palette-*.json | grep -v Virtual | head -4 | tr '\n' ' ')
N=$(PALETTES="$palettes" ROUNDS=$rounds PARTS=$parts TITLES="$t/titles.qml" ATOM_NESTED_W=2227 ATOM_NESTED_H=1253 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" $(( 60 + rounds * 130 )) | tail -1)
cat "$N/out/soak.log"; echo "logs: $N/out"
