#!/bin/bash
# Pictures of a full Atom bar in a nested Plasma, to look at: any edge, any thickness, a light look, many pinned apps, a
# small screen. No checks.
#   tools/nested/look-bar.sh OUT_DIR [STEP...]
# Steps, in order (default: shot:bar): shot:NAME, sheet:KIND (a panel by name, "sheet:" closes), move:X,Y, click:X,Y,
# rclick:X,Y, scroll:N, wait:MS, edit (the taskbar editor), done, thick:PX, edge:EDGE (both as the editor sets them)
#   ATOM_LOOK_EDGE=left|right|top|bottom   ATOM_LOOK_THICK=52   ATOM_LOOK_PINS=6   ATOM_LOOK_STYLE=islands   ATOM_LIGHT=1
#   ATOM_LOOK_EMPTY=1  no usage data for the modules' meters
#   ATOM_NESTED_W/H/SCALE as in run.sh (default 1920x1080 at 1); side by side: ATOM_NESTED_LOCK=1 ATOM_NESTED_ID=x
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
out=${1:?an output folder}; shift
[ $# -gt 0 ] || set -- shot:bar
PAL="$HOME/.local/state/rice/palette-Virtual-0.json"
[ -n "${ATOM_NESTED_LOCK:-}" ] || { [ -e "$PAL" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }; }
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
source "$here/news.sh"
if [ -n "${ATOM_LIGHT:-}" ]; then light_palette "$t/pal.json" || exit 1; else cp "$main" "$t/pal.json"; fi
[ -n "${ATOM_NESTED_LOCK:-}" ] || trap 'rm -f "$PAL"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$t/pal.json'))['_wallpaper'])")
case ${ATOM_LOOK_EDGE:-bottom} in top) loc=3 ff=2 ;; left) loc=5 ff=3 ;; right) loc=6 ff=3 ;; *) loc=4 ff=2 ;; esac
apps=(org.kde.dolphin org.kde.konsole org.kde.kate org.kde.kcalc org.kde.spectacle org.kde.ark org.kde.okular org.kde.gwenview org.kde.discover
      org.kde.plasma-systemmonitor org.kde.kwrite org.kde.filelight org.kde.partitionmanager org.kde.kinfocenter org.kde.haruna org.kde.elisa)
pins=""
for a in "${apps[@]:0:${ATOM_LOOK_PINS:-6}}"; do pins+="${pins:+,}applications:$a.desktop"; done
applet() { printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' "$1" "$2"; }
{
printf '[Containments][1]\nactivityId=\nformfactor=%s\nimmutability=1\nlastScreen=0\nlocation=%s\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n\n' $ff $loc
i=2
for w in com.viviatech.launcher com.viviatech.glimpse com.viviatech.claudeusage com.viviatech.geminiusage com.viviatech.sysstats com.viviatech.network \
         com.viviatech.storage com.viviatech.status com.viviatech.tiling com.viviatech.session com.viviatech.clock com.atom.test.probe; do applet $i $w; i=$((i + 1)); done
cat <<L
[Containments][1][Applets][3][Configuration][General]
launchers=$pins

[Containments][1][General]
AppletOrder=2;3;4;5;6;7;8;9;10;11;12;13
Style=${ATOM_LOOK_STYLE:-islands}
Layout={"version":1,"zones":{"start":[{"id":"launcher","items":[2],"props":{"role":"jewel"}},{"id":"pins","items":[3],"props":{}}],"center":[{"id":"probe","items":[13],"props":{}}],"end":[{"id":"meters","items":[4,5,6,7,8],"props":{}},{"id":"status","items":[9,10,11],"props":{}},{"id":"clock","items":[12],"props":{}}]},"stash":[]}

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
source "$REPO/tools/nested/news.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=%s\n' "$THICK" > "$N/config/plasmashellrc"
[ "$EDGE" = left ] || [ "$EDGE" = right ] && printf '\n[PlasmaViews][Panel 1][Vertical%s]\nthickness=%s\n' "$THICK" "$THICK" >> "$N/config/plasmashellrc"
palette
[ -n "${EMPTY:-}" ] || cp "$HOME"/.cache/claude-usage*.json "$HOME"/.cache/gemini-usage*.json "$N/cache/" 2>/dev/null
/usr/bin/ksystemstats >/dev/null 2>&1 & sensors=$!
start_plasma 9
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript 'locked = false' >/dev/null
$F move $((W / 2)) $((H / 2)) wait 300
while read -r step; do
    a=${step#*:}
    case $step in
        shot:*) sleep 0.6; shot "$a" ;;
        sheet:*) sheet "$a"; sleep 1.6 ;;
        move:*) $F move ${a/,/ } wait 1300 ;;
        click:*) $F move ${a/,/ } wait 150 click wait 1300 ;;
        rclick:*) $F move ${a/,/ } wait 150 rclick wait 1300 ;;
        scroll:*) $F scroll "$a" wait 700 ;;
        wait:*) sleep "$(python3 -c "print($a / 1000)")" ;;
        edit) python3 "$REPO/rice.py" bar edit >> "$N/out/app.log" 2>&1; sleep 3 ;;
        done) python3 "$REPO/rice.py" bar edit --done >> "$N/out/app.log" 2>&1; sleep 2 ;;
        thick:*) qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "panels()[0].height = $a" >/dev/null; sleep 2 ;;
        edge:*) qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "panels()[0].location = '$a'" >/dev/null; sleep 3 ;;
        run:*) $a >/dev/null 2>&1 & sleep 3 ;;
    esac
done < "$STEPS"
kill $sensors 2>/dev/null; stop_plasma
I
chmod +x "$t/inner.sh"
printf '%s\n' "$@" > "$t/steps"
export ATOM_NESTED_W=${ATOM_NESTED_W:-1920} ATOM_NESTED_H=${ATOM_NESTED_H:-1080}
N=$(MAIN_PAL="$t/pal.json" STEPS="$t/steps" EMPTY=${ATOM_LOOK_EMPTY:-} EDGE=${ATOM_LOOK_EDGE:-bottom} THICK=${ATOM_LOOK_THICK:-52} W=$ATOM_NESTED_W H=$ATOM_NESTED_H \
    "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 150 | tail -1)
mkdir -p "$out"; cp "$N"/out/* "$out"/ 2>/dev/null
grep -E "qml|QML" "$N/out/plasmashell.log" | grep -E "rror|Cannot|Unable|not a type|is not defined|[Bb]inding loop" | grep -v "org.kde" | sort -u | head -12
echo "$out"
