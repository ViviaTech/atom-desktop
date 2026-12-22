#!/bin/bash
# The meters on an Atom bar in a nested Plasma: the system rings, the network and the storage (plasmoids/com.viviatech.
# {sysstats,network,storage}), each one's panel opened from its island, the storage's disks as this machine has them, and
# a graph with something in it (some bytes over the loopback don't count: the network's own line may lie flat).
#   tools/nested/test-meters.sh [OUT_DIR]      (copies the log and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
pal="$HOME/.local/state/rice/palette-Virtual-0.json"
[ -e "$pal" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
cp "$main" "$t/pal-base.json"
cp "$main" "$pal"
trap 'rm -f "$pal"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
applet() { printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' "$1" "$2"; }
{
printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n\n'
applet 2 com.viviatech.launcher
applet 3 com.atom.test.islanda
applet 4 com.viviatech.sysstats
applet 5 com.viviatech.network
applet 6 com.viviatech.storage
applet 7 com.viviatech.clock
cat <<L
[Containments][1][General]
AppletOrder=2;3;4;5;6;7
Layout={"version":1,"zones":{"start":[{"id":"launcher","items":[2],"props":{"role":"jewel"}}],"center":[{"id":"probe","items":[3],"props":{}}],"end":[{"id":"meters","items":[4,5,6],"props":{}},{"id":"clock","items":[7],"props":{}}]},"stash":[]}

[Containments][20]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][20][Wallpaper][org.kde.image][General]
Image=file://$wall
L
} > "$t/appletsrc"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=52\n' > "$N/config/plasmashellrc"
cp "$T/pal-base.json" "$PAL"
/usr/bin/ksystemstats >/dev/null 2>&1 & sensors=$!
start_plasma 10
for k in stats network storage; do for i in $(seq 40); do grep -q "ATOM island $k at" "$L" && break; sleep 0.3; done; done
at() { grep -o "ATOM island $1 at [0-9]* [0-9]*" "$L" | tail -1 | cut -d' ' -f5,6; }
curl -fsS --limit-rate 2M -o /dev/null -m 14 https://geo.mirror.pkgbuild.com/iso/latest/archlinux-x86_64.iso 2>/dev/null; sleep 4
mark "stats";   $F move $(at stats) wait 200 click wait 1600; shot stats
mark "network"; $F move $(at network) wait 1600; shot network
mark "storage"; $F move $(at storage) wait 1600; shot storage
mark "first disk"
r=$(grep -o 'ATOM sheet at storage [0-9]* [0-9]* [0-9]* [0-9]*' "$L" | tail -1 | cut -d' ' -f5-8); set -- $r
$F move $(($1 + 60)) $(($2 + 110)) wait 300 click wait 900
kill $sensors; stop_plasma
I
chmod +x "$t/inner.sh"
N=$(PAL="$pal" T="$t" ATOM_NESTED_W=2560 ATOM_NESTED_H=1440 ATOM_NESTED_SCALE=1.15 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 120 | tail -1)
L="$N/out/plasmashell.log"
fail=0
check() { if grep -qE -- "$2" "$L"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
for k in stats network storage; do check "$k: its panel opens" "ATOM shell kind \"$k\" screen Virtual-0"; done
check "a click on a disk opens it (dry)" 'ATOM storage open /'
errs=$(grep -E "viviatech\.(sysstats|network|storage)|qml/Rice/|disks.js" "$L" | grep -E "rror|Cannot|Unable|not a type|is not defined|[Bb]inding loop" | sort -u | head)
if [ -n "$errs" ]; then echo "FAIL no QML errors"; echo "$errs"; fail=1; else echo "ok   no QML errors"; fi
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
exit $fail
