#!/bin/bash
# Game Keeper's game menu and side panel (nested Plasma). The menu is asked for over a test window standing in for the
# game (bin/pad.py's message on the Bus, as Guide held sends it); it opens, the keys walk its tiles, Esc gives the
# keyboard back to the "game"; Use the pointer asks the controller daemon; Windows opens its row and Esc comes back;
# holding Enter on Force quit runs its ring (let go early: nothing), held to the end it would end the game; the
# Launcher and the Power page opened from it come back to it on Esc; the pointer's press on Force quit holds too. Then
# the Control Center's controller button opens the side panel. Nothing is ended or sent for real (Shell.debug:
# "ATOM gamemenu run ...", "ATOM pad choose ..."). Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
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

[Containments][1][Applets][6]
immutability=1
plugin=com.viviatech.launcher

[Containments][1][General]
AppletOrder=6;2;3;4;5
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
echo simplified > "$N/config/atom-test-style"
# (two notices with something to offer, in the session's own state: a Proton build to undo, a broken shader cache)
[ -L "$N/state" ] || [ -L "$N/state/rice" ] || { mkdir -p "$N/state/rice/gamekeeper"; cat > "$N/state/rice/gamekeeper/state.json" <<'S'
{"proton": {"DW-Proton": {"installed": "dwproton-11.0-20", "previous": "dwproton-11.0-19"}},
 "notices": [{"when": "2026-12-21 18:15", "icon": "system_update_alt", "title": "DW-Proton updated: dwproton-11.0-19 → dwproton-11.0-20",
              "body": "Added stubs for kernel32 APIs.\nOld build kept as \"DW-Proton Previous\"; undo with: gamekeeper rollback"},
             {"when": "2026-12-14 00:04", "icon": "cached", "appid": "1", "title": "A Game: Steam's shader cache broke",
              "body": "It isn't launched through Game Keeper. To fix: close Steam, then run gamekeeper adopt 1"}]}
S
}
start_plasma 7
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
for i in $(seq 30); do grep -q "island a at" "$L" && break; sleep 0.3; done
step() { mark "$1"; echo "## $1" >> "$N/out/app.log"; }
ask() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post pad "{\"action\":\"gamemenu\",\"input\":\"keys\",\"pad\":true,\"window\":{\"id\":\"\",\"pid\":$app,\"cls\":\"user app\",\"caption\":\"user app\",\"screen\":\"Virtual-0\"}}" >/dev/null; }
step "focus app";        $F move 800 450 click wait 300 type "a" wait 300
step "open menu";        ask; $F wait 300; shot gm-opening; $F wait 900; shot gm-open
step "esc resumes";      $F key 1 wait 700
step "type b";           $F type "b" wait 300
step "use the pointer";  ask; $F wait 1000 key 106 wait 200 key 28 wait 700
step "windows row";      ask; $F wait 1000 key 106 wait 150 key 106 wait 150 key 28 wait 500; shot gm-windows
step "esc back";         $F key 1 wait 400
step "esc closes";       $F key 1 wait 700
# (fakein lets go of its keys when it exits: the hold runs in the background; Enter goes down 1.5 s in, the shot
# lands about halfway round)
step "hold early";       ask; $F wait 1000 key 108 wait 150 key 106 wait 150 key 106 wait 200 keydown 28 wait 2000 keyup 28 wait 400 & hold=$!; sleep 2.4; shot gm-hold; wait $hold
step "hold through";     $F keydown 28 wait 3500 keyup 28 wait 700
step "launcher";         ask; $F wait 1000 key 106 wait 150 key 106 wait 150 key 106 wait 200 key 28 wait 1800; shot gm-launcher
step "launcher esc";     $F key 1 wait 1500; shot gm-back
step "power";            $F key 108 wait 150 key 106 wait 150 key 106 wait 150 key 106 wait 200 key 28 wait 1500
step "power esc";        $F key 1 wait 1500
step "menu esc";         $F key 1 wait 700
K=$(grep -o 'ATOM gamemenu tile kill at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $(NF-1), $NF}')
R=$(grep -o 'ATOM gamemenu tile resume at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $(NF-1), $NF}')
step "press kill [$K]";  ask; $F wait 1000 move ${K:-800 600} wait 100 move ${K:-800 600} wait 200 press wait 1000 release wait 400
step "click resume [$R]"; $F move ${R:-500 500} wait 200 click wait 800
C=$(grep -o 'ATOM island control at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $5, $6}')
step "open control [$C]"; $F move ${C:-1500 877} click wait 1600
G=$(grep -o 'ATOM control button gamekeeper at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $(NF-1), $NF}')
step "game keeper [$G]";  $F move ${G:-1400 400} click wait 1500; shot gk-panel
step "panel keys";        $F move 200 150 wait 100 key 108 wait 250; $F key 106 wait 400; shot gk-switch; $F key 28 wait 500; shot gk-tuned; $F key 105 wait 200
step "panel notice";      for i in 1 2 3 4 5 6; do $F key 108 wait 250; grep "ATOM gamekeeper sel" "$L" | tail -1 | grep -q "sel 6" && break; done; $F wait 300; shot gk-notice; $F key 28 wait 500
step "panel end";         for i in 1 2; do $F key 108 wait 250; done; shot gk-end
step "panel esc";         $F key 1 wait 800
step "a steam game";      qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post pad "{\"action\":\"gamemenu\",\"input\":\"pad\",\"pad\":true,\"window\":{\"id\":\"\",\"pid\":$app,\"cls\":\"steam_app_3513350\",\"caption\":\"Wuthering Waves\",\"screen\":\"Virtual-0\"}}" >/dev/null
                          $F wait 2500; shot gm-art; $F key 1 wait 700
step end
kill $app; stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 150 | tail -1)
L="$N/out/plasmashell.log"
fail=0
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
between() { sed -n "/ATOM ## $2/,/ATOM ## $3/p" "$L" | grep -q -- "$4" && echo "ok   $1" || { echo "FAIL $1"; fail=1; }; }
notbetween() { sed -n "/ATOM ## $2/,/ATOM ## $3/p" "$L" | grep -q -- "$4" && { echo "FAIL $1"; fail=1; } || echo "ok   $1"; }
between "the Bus message opened the menu"        "open menu" "esc resumes" 'ATOM gamemenu Virtual-0 phase open'
between "...with its eight tiles"                "open menu" "esc resumes" 'ATOM gamemenu tile power at'
between "Esc closed it"                          "esc resumes" "type b" 'ATOM gamemenu Virtual-0 phase closed'
check   "the keyboard went back to the game"     'app typed "ab"' "$N/out/app.log"
between "Use the pointer asked the daemon"       "use the pointer" "windows row" 'ATOM pad choose .* desktop'
between "...and closed the menu"                 "use the pointer" "windows row" 'phase closing'
notbetween "Windows opened its row, not closing" "windows row" "esc back" 'phase closing'
notbetween "Esc in the row came back to the tiles" "esc back" "esc closes" 'phase closing'
between "...and Esc again closed it"             "esc closes" "hold early" 'phase closing'
between "holding Enter on Force quit ran the ring" "hold early" "hold through" 'ATOM gamemenu hold [0-9]'
between "letting go early cancelled it"          "hold early" "hold through" 'ATOM gamemenu hold cancelled'
notbetween "...and ended nothing"                "hold early" "hold through" 'ATOM gamemenu run kill'
between "held to the end it ends the game (dry)" "hold through" "launcher" "ATOM gamemenu run kill"
between "the Launcher tile opened the launcher"  "launcher" "launcher esc" 'shell kind "launcher"'
between "Esc in the launcher came back to the menu" "launcher esc" "power" 'shell kind "gamemenu"'
between "the Power tile opened the power page"   "power" "power esc" 'shell kind "power"'
between "Esc on the power page came back to the menu" "power esc" "menu esc" 'shell kind "gamemenu"'
between "the pointer's press on Force quit holds" "press kill" "click resume" 'ATOM gamemenu hold cancelled'
between "a click on Resume closed it"            "click resume" "open control" 'phase closing'
notbetween "nothing ran when it shouldn't have"  "focus app" "hold through" 'ATOM gamemenu run'
between "the controller button opened Game Keeper's panel" "game keeper" "panel keys" 'shell kind "gamekeeper"'
between "...with its data"                       "game keeper" "panel esc" 'ATOM gamekeeper panel games'
between "Right goes to a game's switch, Enter turns it (dry)" "panel keys" "panel notice" 'ATOM gamekeeper run tune [0-9]* o[nf]'
between "Enter on a notice fixes what it says (dry)" "panel notice" "panel end" 'ATOM gamekeeper run tune 1 on'
between "the keys go through to Settings"         "panel end" "panel esc" 'ATOM gamekeeper sel 10'
n=$(sed -n "/ATOM ## panel keys/,/ATOM ## panel esc/p" "$L" | grep -c 'ATOM gamekeeper sel')
[ "$n" -ge 2 ] && echo "ok   the keys walk it" || { echo "FAIL the keys walk it"; fail=1; }
errs=$(grep -E "GameMenu|gamekeeper/|Pad.qml|Shell.qml|panels/control/" "$L" | grep -E "Error|TypeError|ReferenceError|Cannot|Unable|not a type|is not defined|Could not set|Binding loop|Invalid property|no panel for" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
