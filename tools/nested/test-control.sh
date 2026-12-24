#!/bin/bash
# The control center's sound, screens and keys in a nested Plasma on two screens (a dark palette on the left, a
# light one on the right), with shots of both. What it touches of the real machine, and how it is put back:
#   - PipeWire: a silent null sink "Speakers" for the test (unloaded after) and silent test streams on it (Zen twice,
#     Spotifast once: names WirePlumber already keeps at 100 %, so its saved state doesn't change), stopped after;
#     the volumes and mutes of the default output and input are read before and compared after;
#   - nothing applies inside: under Shell.debug the control center only logs volumes, mutes, brightness and toggles
#     ("ATOM control volume ...");
#   - palettes for the virtual screens (palette-Virtual-0/1.json in the state dir, as showcase.sh does), removed after.
# On the nested bus (tools/nested/fake-services.py): brightness for three displays (one internal, two slow like DDC)
# and two MPRIS players. The keys walk the panel but never press Enter or Space on a toggle (Enter only picks up a tall slider,
# opens a pill's page and picks a time for Do Not Disturb: all of it only logged). A desktop per screen: without them Plasma puts both panels on the first.
#   tools/nested/test-control.sh [OUTDIR]          exit 0 = all good
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
out=$(realpath -m "${1:-}")
state="$HOME/.local/state/rice"
for o in 0 1; do [ -e "$state/palette-Virtual-$o.json" ] && { echo "palette-Virtual-$o.json is already there: not touching it" >&2; exit 2; }; done
t=$(mktemp -d)
pids=()
sinkmod=""
before() { { pactl get-default-sink; pactl get-default-source; pactl get-sink-volume @DEFAULT_SINK@; pactl get-sink-mute @DEFAULT_SINK@
             pactl get-source-volume @DEFAULT_SOURCE@; pactl get-source-mute @DEFAULT_SOURCE@; } 2>&1 | grep -v atom_test; }
cleanup() {
    for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done
    [ -n "$sinkmod" ] && pactl unload-module "$sinkmod" 2>/dev/null
    sleep 0.5
    rm -f "$state/palette-Virtual-0.json" "$state/palette-Virtual-1.json" "$HOME"/.cache/rice/glass/Virtual-* "$HOME"/.cache/rice/glass-full/Virtual-*
    before > "$t/audio-after"
    if ! diff -q "$t/audio-before" "$t/audio-after" >/dev/null; then echo "WARNING: the real audio state differs:"; diff "$t/audio-before" "$t/audio-after"; fi
    rm -rf "$t"
}
trap cleanup EXIT
before > "$t/audio-before"

# the palettes: the main screen's wallpaper (dark) on Virtual-0, a light wallpaper with light_ui on Virtual-1
python3 - "$repo" "$state" <<'P' || exit 1
import json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from atom import screens, util
ss = screens.screens()
s = next((x for x in ss if x["main"]), ss[0])
dark = Path(json.loads((Path(sys.argv[2]) / "palette.json").read_text()).get("_wallpaper", ""))
light = Path.home() / "Pictures/Wallpapers/wallhaven-2yzoly.png"
for i, (img, cfg) in enumerate([(dark, util.settings()), (light, dict(util.settings(), light_ui=True))]):
    p = screens.screen_palette(dict(s, name=f"Virtual-{i}"), img, cfg, desk={"media": False, "clawd": False, "theme": ""})
    (Path(sys.argv[2]) / f"palette-Virtual-{i}.json").write_text(json.dumps(p, indent=2) + "\n")
    print("palette", i, p.get("_mood"), p.get("_scheme"), p["primary"])
P

# silent sound on a null sink
python3 - "$t/silence.wav" <<'P'
import sys, wave
w = wave.open(sys.argv[1], "wb"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000)
w.writeframes(b"\0\0" * 8000 * 150); w.close()
P
sinkmod=$(pactl load-module module-null-sink sink_name=atom_test_out sink_properties='device.description="Speakers"')
play() { pw-play --target atom_test_out -P "{ application.name = \"$1\" media.name = \"$2\" application.icon_name = \"$3\" }" "$t/silence.wav" >/dev/null 2>&1 & pids+=($!); }
play Zen AudioCallbackDriver zen-browser
play Zen AudioCallbackDriver zen-browser
play Spotifast Spotifast spotify
sleep 1
pactl list short sink-inputs | grep -c . | xargs echo "test streams:"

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
plugin=org.kde.plasma.panelspacer

[Containments][1][Applets][4]
immutability=1
plugin=com.viviatech.status

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.shell

[Containments][1][General]
AppletOrder=2;3;4;5

[Containments][6]
activityId=
formfactor=2
immutability=1
lastScreen=1
location=4
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][6][Applets][7]
immutability=1
plugin=com.atom.test.islanda

[Containments][6][Applets][8]
immutability=1
plugin=org.kde.plasma.panelspacer

[Containments][6][Applets][9]
immutability=1
plugin=com.viviatech.status

[Containments][6][Applets][10]
immutability=1
plugin=com.viviatech.shell

[Containments][6][General]
AppletOrder=7;8;9;10

[Containments][11]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][12]
activityId=
formfactor=0
immutability=1
lastScreen=1
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
python3 "$REPO/tools/nested/fake-services.py" --lag 150 \
    --display "display0:Built-in Screen:1:80" --display "display1:ASUSTek COMPUTER INC VG27AQA1A:0:60" --display "display2:Mi TV:0:100" \
    --player "Zen:Lo-fi beats to relax to:Lofi Girl" --player "Spotifast:Teardrop:Massive Attack" > "$N/out/fake.log" 2>&1 & fake=$!
sleep 1
start_plasma 8
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
for i in $(seq 40); do [ "$(grep -c 'ATOM island control at' "$L")" -ge 2 ] && break; sleep 0.3; done
C0=$(grep -o 'ATOM island control at [0-9]* [0-9]*' "$L" | awk '$5 < 1600 {print $5, $6}' | tail -1)
C1=$(grep -o 'ATOM island control at [0-9]* [0-9]*' "$L" | awk '$5 >= 1600 {print $5, $6}' | tail -1)
[ -n "$C0" ] || C0="1560 877"
[ -n "$C1" ] || C1="3160 877"
step() { mark "$1"; echo "## $1" >> "$N/out/app.log"; }
K_UP=103; K_DOWN=108; K_LEFT=105; K_RIGHT=106; K_TAB=15; K_ESC=1; K_MENU=127; K_ENTER=28
step "focus app";        $F move 800 450 click wait 300 type "a" wait 300
step "settle";           $F move $C0 wait 1500
to() {      # to LABEL KEY: walk the focus that way until it's there
    local i
    for i in $(seq 14); do
        grep 'ATOM control focus' "$L" | tail -1 | grep -qF "\"$1\"" && return 0
        $F key "$2" wait 160
    done
    echo "qml: ATOM no way to $1" >> "$L"; return 1
}
step "open control 0";   $F move $C0 click wait 1800; shot c0-open
step "keys: first";      $F key $K_DOWN wait 700; shot c0-key-first
step "keys: up";         to "Zen" $K_UP; $F wait 300; shot c0-key-walk
step "keys: menu";       $F key $K_MENU wait 900; shot c0-expanded
step "keys: left";       $F key $K_LEFT wait 150; $F key $K_LEFT wait 150; shot c0-key-step; $F wait 500; $F key $K_MENU wait 700
step "keys: tall";       to "Wi-Fi" $K_DOWN; to "Brightness" $K_RIGHT; $F key $K_ENTER wait 250; $F key $K_UP wait 150; $F key $K_UP wait 250; shot c0-key-grab; $F key $K_ENTER wait 200; $F key $K_RIGHT wait 300
step "keys: mute";       $F key $K_MENU wait 300; $F key $K_MENU wait 200; to "Devices" $K_DOWN; $F wait 200; shot c0-key-pill
step "keys: devices";    $F key $K_ENTER wait 1100; shot c0-devices
step "esc back";         $F key $K_ESC wait 800; shot c0-back
step "esc";              $F key $K_ESC wait 900
step "open control 1";   $F move $C1 click wait 1800; shot c1-open
step "keys: screens";    $F key $K_DOWN wait 200; to "Wi-Fi" $K_DOWN; to "Brightness" $K_RIGHT; to "Screens" $K_DOWN; $F key $K_ENTER wait 1100; shot c1-screens
step "esc back 1";       $F key $K_ESC wait 700
step "keys: quiet";      to "Brightness" $K_UP; to "Bluetooth" $K_LEFT; to "Night light" $K_DOWN; to "Do Not Disturb" $K_LEFT; $F key $K_MENU wait 900; shot c1-quiet; $F key $K_ENTER wait 700
step "esc 1";            $F key $K_ESC wait 800
step "type b";           $F move 800 450 click wait 300 type "b" wait 300
step end
kill $app $fake; stop_plasma
I
chmod +x "$t/inner.sh"
N=$(ATOM_NESTED_OUTPUTS=2 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 120 | tail -1)
L="$N/out/plasmashell.log"
[ -n "$out" ] && { mkdir -p "$out"; cp "$N"/out/*.png "$out"/ 2>/dev/null; }
fail=0
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "the island opened the control center" 'shell kind "control"' "$L"
check "Zen is one app with its streams (the user's own Zen may be playing too)" 'ATOM control apps .*"app":"Zen"[^]]*"streams":\["[^]]*","Stream 2' "$L"
check "Spotifast's stream is named by its player" 'ATOM control apps .*"app":"Spotifast","sub":"Teardrop[^"]*"' "$L"
check "the screens are listed" 'ATOM control screen' "$L"
check "the panel opened on both screens" 'ATOM shell kind "control" screen Virtual-1' "$L"
check "Left on Zen's row steps both its streams (dry)" 'ATOM control volume AudioCallbackDriver' "$L"
check "Enter on the Devices pill opened its page" 'ATOM control page audio' "$L"
check "keyboard back to the app (the very first key can be lost while the app starts)" 'app typed "a\?b"' "$N/out/app.log"
check "the first key shows the focus on Wi-Fi" 'ATOM control focus tile "Wi-Fi"' "$L"
check "Up from Wi-Fi reaches Zen's row (the extras are above)" 'ATOM control focus level "Zen"' "$L"
check "Enter picks up the tall brightness" 'ATOM control picked up Brightness' "$L"
check "Up then changes it (dry), this screen's own" 'ATOM control brightness display0' "$L"
check "the Menu key mutes from the volume (dry)" 'ATOM control mute' "$L"
check "every screen is on the Screens page" 'ATOM control page screens' "$L"
check "Do Not Disturb asks for how long" 'ATOM control run dnd hour' "$L"
check "the keys found their way everywhere" "ATOM ## end" "$L"
grep "ATOM no way to" "$L" && fail=1
check "the devices page focuses a device" 'ATOM control focus row' "$L"
if awk '/ATOM control page main/ { back = 1; next } back && /ATOM control focus/ { print; exit }' "$L" | grep -q 'button "Devices"'; then
    echo "ok   Esc from the page brings the focus back to the pill"; else echo "FAIL Esc from the page brings the focus back to the pill"; fail=1; fi
errs=$(grep -E "Control|Sound|Screens|Level|Card|status|parts/|Atom" "$L" | grep -E "Error|TypeError|ReferenceError|Cannot|Unable|not a type|is not defined|Could not set|Binding loop|Invalid property|no panel for" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
