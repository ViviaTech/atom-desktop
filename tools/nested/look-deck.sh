#!/bin/bash
# Pictures of the look deck (qml/Atom/look/) and the Customize page (qml/Atom/customize/) in a nested Plasma, to look at: any screen size,
# taskbar edge, a light look. No checks.
#   tools/nested/look-deck.sh OUT_DIR [STEP...]
# Steps, in order (default: tab:whole shot:whole): tab:NAME, key:CODE, shot:NAME, move:X,Y, click:X,Y, pad:BUTTON, wait:MS,
# at:PLACE.PART (the Customize page there; at: alone, all of it), theme:SECTION (the launcher's Theme page), hand:WORDS (fakein's own: move, press, release, wheel…, spaces as +; one hand: what it presses it lets go of itself), hold:WORDS (the same, going on while the next steps run), rice:WORDS (a command of Atom's, spaces as +), say:WORDS (and its answer), window (an app with a window of its own), screen:WORDS (kscreen-doctor's: output.Virtual-1.scale.1.5)
#   ATOM_LOOK_EDGE=left|right|top|bottom   ATOM_LOOK_WALL=PICTURE   ATOM_LOOK_WALLS=N (that many more in the folder)   ATOM_LIGHT=1   ATOM_NESTED_W/H/SCALE/OUTPUTS/ID as in run.sh
# Its whole home is a throwaway one, so what's chosen is worn for real there (no Shell.debug).
set -u
here=$(cd "$(dirname "$0")" && pwd)
out=${1:?an output folder}; shift
[ $# -gt 0 ] || set -- tab:whole shot:whole
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID=${ATOM_NESTED_ID:-deck} ATOM_NESTED_W=${ATOM_NESTED_W:-1920} ATOM_NESTED_H=${ATOM_NESTED_H:-1080}
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
wall=${ATOM_LOOK_WALL:-$HOME/Pictures/Wallpapers/wallhaven-2yzoly.png}
mkdir -p "$t/walls"; cp "$wall" "$t/walls/"
find "$(dirname "$wall")" -maxdepth 1 -name '*.jpg' | sort | head -n "${ATOM_LOOK_WALLS:-0}" | xargs -r cp -t "$t/walls/"
python3 - "$t" "${ATOM_LOOK_EDGE:-bottom}" "${ATOM_NESTED_OUTPUTS:-1}" <<'PY'
import json, sys
from pathlib import Path
t, edge, screens = Path(sys.argv[1]), sys.argv[2], int(sys.argv[3])
loc, ff = {"top": (3, 2), "left": (5, 3), "right": (6, 3)}.get(edge, (4, 2))
apps = ["dolphin", "konsole", "kate", "kcalc", "gwenview"]
out = []
for s in range(screens):
    c = 1 + 20 * s
    ws = ["launcher", "glimpse", "sysstats", "network", "status", "clock"]
    layout = {"version": 1, "zones": {"start": [{"id": "go", "items": [c + 1], "props": {"role": "jewel"}}, {"id": "pins", "items": [c + 2], "props": {}}], "center": [],
                                      "end": [{"id": "meters", "items": [c + 3, c + 4], "props": {}}, {"id": "status", "items": [c + 5], "props": {}}, {"id": "time", "items": [c + 6], "props": {}}]}, "stash": []}
    out.append(f"[Containments][{c}]\nactivityId=\nformfactor={ff}\nimmutability=1\nlastScreen={s}\nlocation={loc}\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n")
    for i, w in enumerate(ws):
        out.append(f"[Containments][{c}][Applets][{c + 1 + i}]\nimmutability=1\nplugin=com.viviatech.{w}\n")
    out.append(f"[Containments][{c}][Applets][{c + 2}][Configuration][General]\nlaunchers={','.join(f'applications:org.kde.{a}.desktop' for a in apps)}\n")
    out.append(f"[Containments][{c}][General]\nAppletOrder={';'.join(str(c + 1 + i) for i in range(len(ws)))}\nLayout={json.dumps(layout, separators=(',', ':'))}\nStyle=islands\n")
    out.append(f"[Containments][{90 + s}]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen={s}\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n")
(t / "appletsrc").write_text("\n".join(out))
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/deck.sh"
qdbus6 org.kde.KWin /KWin supportInformation | grep -iE "opengl renderer|compositing type" >> "$N/out/gpu.txt"
deck_home
start_plasma 9
R "$HOME/Pictures/Wallpapers/$(basename "$WALL")" --screen all
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "locked = false; desktops().forEach(d => d.addWidget('com.viviatech.desk', 900, 0, 60, 60))" >/dev/null       # (the taskbar editor refuses a locked bar)
sleep 2
$F move $((ATOM_W / 2)) 300 wait 300
while read -r step; do
    a=${step#*:}
    case $step in
        tab:*) deck "$a"; sleep 1.6 ;;
        at:*) R customize ${a//./ } --screen Virtual-0; sleep 2.2 ;;
        key:*) $F key "$a" wait 500 ;;
        shot:*) shot "$a" ;;
        move:*) $F move ${a/,/ } wait 600 ;;
        click:*) $F move ${a/,/ } wait 150 click wait 900 ;;
        hand:*) $F ${a//+/ } wait 500 ;;
        hold:*) $F ${a//+/ } & sleep 1 ;;
        say:*) echo "-- $a: $("$REPO/rice.py" ${a//+/ } 2>&1)" >> "$N/out/said.txt" ;;
        pad:*) python3 "$REPO/tools/nested/pad.py" "$a"; sleep 0.8 ;;
        wait:*) sleep "$(python3 -c "print($a / 1000)")" ;;
        rice:*) R ${a//+/ }; sleep 1.5 ;;
        screen:*) kscreen-doctor ${a//+/ } >/dev/null 2>&1; sleep 2 ;;
        theme:*) qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post themeOpen "{\"tab\":\"$a\",\"at\":$(date +%s)}" >/dev/null
                 qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; sleep 3 ;;
        window) kcalc >/dev/null 2>&1 & sleep 3 ;;
    esac
done < "$STEPS"
stop_plasma
I
chmod +x "$t/inner.sh"
printf '%s\n' "$@" > "$t/steps"
N=$(STEPS="$t/steps" WALLS="$t/walls" WALL="$wall" LIGHT=${ATOM_LIGHT:-} ATOM_W=$ATOM_NESTED_W "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" "${ATOM_LOOK_TIME:-150}" | tail -1)
mkdir -p "$out"; cp "$N"/out/* "$out"/ 2>/dev/null
grep "ATOM customize" "$N/out/plasmashell.log" | tail -n 40
grep -E "Error|is not defined|not a type|Unable to assign|Cannot|[Bb]inding loop" "$N/out/plasmashell.log" | grep -v "org.kde\|LogoutPrompt" | sort | uniq -c | sort -rn | head -14
grep "^exit [1-9]" "$N/out/rice.log"
cat "$N/out/said.txt" 2>/dev/null
rm -rf "$N/home"
echo "$out"
