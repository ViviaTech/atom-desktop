#!/bin/bash
# Look at the launcher as it is on the main screen: a nested Plasma (run.sh) the main screen's size and scale
# (2560x1440 @1.15 by default: ATOM_NESTED_W/H/SCALE), its real palette and wallpaper, the launcher's jewel
# on a bar, Shell.debug on (nothing on the Theme page is applied: dry runs). Then a list of steps:
#
#   tools/nested/look-launcher.sh OUTDIR step...   (env: ATOM_STYLE=atom a launcher style; ATOM_MYAPPS=1 your apps; ATOM_WALL=FILE its palette;
#                                                   ATOM_MATERIALS=TASKBAR,LAUNCHER,PANELS,WINDOWS,KEYBOARD the screen's materials,
#                                                   e.g. matte,matte,solid,liquid,clear;
#                                                   ATOM_BAR=1 the bar is Atom's (else KDE's panel), and with
#                                                   ATOM_NESTED_OUTPUTS=2 the second screen has one too;
#                                                   ATOM_PLACES=JSON what each place adds, as settings material_places:
#                                                   '{"keys":{"material":"satin","tint":"accent"}}')
#     open | meta            open it (the jewel; meta = the launcher shortcut)
#     key:CODE               a key (evdev codes: 108 down, 103 up, 105 left, 106 right, 28 enter, 1 esc, 15 tab)
#     type:TEXT  wait:MS  move:X,Y  click  clickat:X,Y (a move, then the click: fresh surface)  rclick  rclickat:X,Y  wheel:N  drag:X1,Y1,X2,Y2  glide:X1,Y1,X2,Y2,MS (no button)
#     power                  click the power button (the power page over the launcher)
#     theme                  click the palette (Theme page);  shot:NAME   a screenshot (OUTDIR/NAME.png)
#     pad:BUTTONS            a pretend gamepad (tools/nested/pad.py: south east dpad-down ...), if built
#     osk:JSON               the on-screen keyboard, as the controller's daemon talks to it ({"osk":"show"}, {"osk":"press","held":true} ...)
#     post:TOPIC=JSON        a message on the shell's Bus
#     prompt:METHOD          what asks KDE for its log-out screen (promptAll, promptShutDown ...): the power page
#     fullscreen:MS          a fullscreen app comes up for so long, then goes (the closed launcher gives its graphics back)
#     log:WORDS              a mark in the log
# Coordinates are logical, on the nested screen. OUTDIR also gets plasmashell.log.
set -u
here=$(cd "$(dirname "$0")" && pwd)
out=$(realpath -m "$1"); shift
mkdir -p "$out"
state="$HOME/.local/state/rice"
pal="$state/palette-Virtual-0.json"
[ -e "$pal" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
trap 'rm -f "$pal" "$state/palette-Virtual-1.json" "$HOME"/.cache/rice/glass/Virtual-0-* "$HOME"/.cache/rice/glass-full/Virtual-0-*; rm -rf "$t"' EXIT
if [ -n "${ATOM_WALL:-}" ]; then   # another wallpaper: the palette the theme engine makes for it (as the virtual screen)
    python3 -c '
import json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from atom import screens, util
ss = screens.screens()
s = next((x for x in ss if x["main"]), ss[0])
p = screens.screen_palette(dict(s, name="Virtual-0"), Path(sys.argv[2]), util.settings(), desk={"media": True, "clawd": True, "theme": ""})
Path(sys.argv[3]).write_text(json.dumps(p, indent=2) + "\n")
' "$(cd "$(dirname "$0")/../.." && pwd)" "$(realpath "$ATOM_WALL")" "$pal" || exit 1
else
    cp "$("$here/main-palette.sh")" "$pal" || exit 2
fi
if [ -n "${ATOM_MATERIALS:-}" ]; then   # the screen's materials (atom/materials.py), as its palette carries them
    python3 -c '
import json, sys
p = json.load(open(sys.argv[1]))
p["_materials"] = dict(zip(("taskbar", "launcher", "sheets", "windows", "keyboard"), sys.argv[2].split(",")))
json.dump(p, open(sys.argv[1], "w"), indent=2)
' "$pal" "$ATOM_MATERIALS" || exit 1
fi
if [ -n "${ATOM_PLACES:-}" ]; then
    python3 -c '
import json, sys
p = dict(json.load(open(sys.argv[1])), _places=json.loads(sys.argv[2]))
json.dump(p, open(sys.argv[1], "w"), indent=2)
' "$pal" "$ATOM_PLACES" || exit 1
fi
wall=$(python3 -c "import json; print(json.load(open('$pal'))['_wallpaper'])")
t=$(mktemp -d)
container=org.kde.panel layout="" applets="2;3;4;5"
if [ -n "${ATOM_BAR:-}" ]; then
    container=com.viviatech.bar applets="2;4"
    layout='Layout={"version":1,"zones":{"start":[{"id":"launcher","items":[2],"props":{"role":"jewel"}}],"center":[],"end":[{"id":"test","items":[4],"props":{}}]},"stash":[]}'
fi
cat > "$t/appletsrc" <<A
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=$container
wallpaperplugin=org.kde.image

[Containments][1][Applets][2]
immutability=1
plugin=com.viviatech.launcher

[Containments][1][Applets][3]
immutability=1
plugin=org.kde.plasma.panelspacer

[Containments][1][Applets][4]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.shell

[Containments][1][General]
AppletOrder=$applets
$layout

[Containments][8]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][8][Wallpaper][org.kde.image][General]
Image=file://$wall
A
if [ -n "${ATOM_BAR:-}" ] && [ "${ATOM_NESTED_OUTPUTS:-1}" = 2 ]; then      # (a bar on the second screen as well)
    cp "$pal" "$state/palette-Virtual-1.json"
    cat >> "$t/appletsrc" <<A

[Containments][20]
activityId=
formfactor=2
immutability=1
lastScreen=1
location=4
plugin=com.viviatech.bar
wallpaperplugin=org.kde.image

[Containments][20][Applets][21]
immutability=1
plugin=com.viviatech.launcher

[Containments][20][General]
AppletOrder=21
Layout={"version":1,"zones":{"start":[{"id":"launcher","items":[21],"props":{"role":"jewel"}}],"center":[],"end":[]},"stash":[]}

[Containments][28]
activityId=
formfactor=0
immutability=1
lastScreen=1
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
A
fi
printf '%s\n' "$@" > "$t/steps"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
rm -f "$N/config/atom-test-style"      # (the nested config outlives a run: a style from the last one mustn't stay)
[ -n "$ATOM_STYLE" ] && printf '%s\n' "$ATOM_STYLE" > "$N/config/atom-test-style"     # the launcher style to look at (tests only)
if [ -n "$ATOM_MYAPPS" ]; then   # the user's own apps, icons and usage (Steam's games, pins, recents), as showcase.sh does
    mkdir -p "$N/data" "$N/config"
    ln -sfn "$HOME/.local/share/applications" "$N/data/applications"
    ln -sfn "$HOME/.local/share/icons" "$N/data/icons"
    cp -r "$HOME/.local/share/kactivitymanagerd" "$N/data/" 2>/dev/null
    cp "$HOME/.config/kactivitymanagerdrc" "$N/config/" 2>/dev/null
fi
start_plasma 8
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "desktops().forEach(d => { d.wallpaperPlugin = 'org.kde.image'; d.currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General']; d.writeConfig('Image', 'file://$WALL') })" >/dev/null
sleep 1
J=$(grep -o 'ATOM island launcher at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $5, $6}')
while read -r s; do
    [ -z "$s" ] && continue
    mark "$s"
    case "$s" in
        open)    $F move ${J:-30 1230} click wait 1600 ;;
        meta)    qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; $F wait 1800 ;;
        theme)   T=$(grep -o 'ATOM home tabs at .* theme at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $(NF-1), $NF}'); $F move ${T:-2000 50} click wait 1400 ;;
        power)   T=$(grep -o 'ATOM home tabs at .* power at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $(NF-1), $NF}'); $F move ${T:-2100 50} click wait 1600 ;;
        key:*)   $F key "${s#key:}" wait 120 ;;
        type:*)  $F type "${s#type:}" wait 200 ;;
        wait:*)  $F wait "${s#wait:}" ;;
        move:*)  $F move $(echo "${s#move:}" | tr ',' ' ') ;;
        clickat:*) $F move $(echo "${s#clickat:}" | tr ',' ' ') click wait 120 ;;
        click)   $F click wait 120 ;;
        rclick)  $F click right wait 300 ;;
        rclickat:*) $F move $(echo "${s#rclickat:}" | tr ',' ' ') wait 150 click right wait 300 ;;
        wheel:*) $F wheel "${s#wheel:}" wait 100 ;;
        drag:*)  $F drag $(echo "${s#drag:}" | tr ',' ' ') ;;
        glide:*) $F glide $(echo "${s#glide:}" | tr ',' ' ') ;;
        pad:*)   python3 "$REPO/tools/nested/pad.py" ${s#pad:} ;;
        shot:*)  shot "${s#shot:}" ;;
        osk:*)   qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post pad "${s#osk:}" >/dev/null ;;
        post:*)  p=${s#post:}; qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post "${p%%=*}" "${p#*=}" >/dev/null ;;
        prompt:*) qdbus6 org.kde.LogoutPrompt /LogoutPrompt "org.kde.LogoutPrompt.${s#prompt:}" >/dev/null ;;
        fullscreen:*) printf 'import QtQuick\nWindow { visibility: Window.FullScreen; visible: true; color: "black" }\n' > "$N/full.qml"
                 qml6 "$N/full.qml" >/dev/null 2>&1 & fs=$!; $F wait "${s#fullscreen:}"; kill $fs; $F wait 700 ;;
        log:*)   ;;
    esac
    case "$s" in move:*) ;; *) $F wait 60 ;; esac
done < "$STEPS"
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(STEPS="$t/steps" WALL="$wall" ATOM_NESTED_DIR="${XDG_RUNTIME_DIR:-/tmp}/atom-look" ATOM_NESTED_W=${ATOM_NESTED_W:-2560} ATOM_NESTED_H=${ATOM_NESTED_H:-1440} \
    ATOM_NESTED_SCALE=${ATOM_NESTED_SCALE:-1.15} "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" ${LOOK_SECS:-150} | tail -1)
cp "$N"/out/*.png "$N/out/plasmashell.log" "$out"/ 2>/dev/null
grep -E "launcher|Stage|Home|Theme|Atom|Jewel|TopButton|DeskMap|Pad" "$N/out/plasmashell.log" | grep -E "Error|error:|TypeError|ReferenceError|Cannot|Unable|not a type|is not defined|Invalid property" | sort -u | head -20
echo "out: $out"
