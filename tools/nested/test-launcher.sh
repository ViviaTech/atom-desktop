#!/bin/bash
# The launcher (Atom Home) in a nested Plasma (tools/nested/run.sh): it opens out of the jewel, the arrows
# walk the rows, Tab switches pages, typing searches; Esc clears the query, leaves the search, then closes
# it and the keyboard goes back to the app; Meta (plasmashell's activateLauncherMenu) opens it on the
# active window's screen; its top bar's layers open the Customize page (Esc there is the desktop again; test-customize.sh does the
# rest of it); the wheel scrolls; the input used last wins; a left click on bare space keeps it open, a right click closes it; a pretend
# game controller (pad.py) walks it, opens that page with Y, and opens the launcher too. Screenshots in the logs folder. Exit 0 = all good.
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
AppletOrder=2;3;4;5
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf 'simplified\n' > "$N/config/atom-test-style"     # this tests the simplified style, whatever the user picked
start_plasma 7
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
for i in $(seq 30); do grep -q "island a at" "$L" && break; sleep 0.3; done
for i in $(seq 40); do grep -q "app active true" "$N/out/app.log" && break; sleep 0.25; done      # (its window is up: without it the first letter opens the search)
J=$(grep -o 'ATOM island launcher at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $5, $6}')
[ -n "$J" ] || J="40 877"
step() { mark "$1"; echo "## $1" >> "$N/out/app.log"; }
step "focus app";       $F move 800 450 click wait 300 type "a" wait 300
step "click jewel";     $F move $J click wait 120; shot l-grow-1; $F wait 250; shot l-grow-2; $F wait 1500; shot l-open
step "down";            $F key 108 wait 900; shot l-down
step "right";           $F key 106 wait 600
step "tab";             $F key 15 wait 1100; shot l-apps
step "type";            $F type "fire" wait 1500; shot l-search
step "esc clears";      $F key 1 wait 500
step "esc leaves search"; $F key 1 wait 600
step "esc closes";      $F key 1 wait 200; shot l-closing; $F wait 900; shot l-closed
step "type x (app?)";   $F type "x" wait 300
step "meta";            qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; $F wait 2200; shot l-meta
T=$(grep -o 'ATOM home tabs at .* customize at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $(NF-1), $NF}')
step "customize [$T]";  $F move ${T:-1470 50} click wait 2600; shot l-customize
step "customize left";  $F key 1 wait 1500; shot l-customize-left
step "meta after it";   qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; $F wait 2200
step "wheel down";      $F move 800 620 wait 300 wheel 15 wait 1000; shot l-wheel     # (the wheel scrolls the page)
step "wheel up";        $F move 802 620 wait 300 wheel -15 wait 1000
step "keys first";      $F key 106 wait 1300
P=$(grep -o 'ATOM home focus at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $(NF-1) - 110, $NF}')    # the tile before it (there may be no next one)
step "pointer on a tile [$P]"; $F move 900 300 wait 100 glide 900 300 ${P:-640 700} 250 wait 700; shot l-hover
step "pointer still, keys"; $F key 106 wait 600 key 105 wait 600
step "pad";             python3 "$REPO/tools/nested/pad.py" down right north; $F wait 2400; shot l-pad       # Y: Customize
step "pad back";        python3 "$REPO/tools/nested/pad.py" east; $F wait 1500                                  # B: left
step "meta for the pad"; qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; $F wait 2200
step "pad search";      python3 "$REPO/tools/nested/pad.py" up up up up right right right; $F wait 300; grep "ATOM home line" "$L" | tail -1 | grep -q "top search" && python3 "$REPO/tools/nested/pad.py" south; $F wait 1500; shot l-pad-search     # up to the top bar, along to the search: the keyboard comes with it
step "pad search left"; python3 "$REPO/tools/nested/pad.py" east; $F wait 900                                    # B: the search goes, and the keyboard
step "left click, bare"; $F move 1450 760 click wait 900; shot l-left-click     # (bare space: a left click keeps it open)
step "right click, bare"; $F move 1452 760 click right wait 1300                # (a right click closes it)
step "meta reopens";    qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; $F wait 2200
step "meta closes";     qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; $F wait 1200; shot l-meta-closed
step "type y (app?)";   $F type "y" wait 300
step "meta again";      qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; $F wait 2200
step "pad closes";      python3 "$REPO/tools/nested/pad.py" east; $F wait 1200      # B at Home: the launcher closes from inside the pad's read
step "type z (app?)";   $F type "z" wait 300
step "meta after the pad"; qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; $F wait 1500; shot l-again
step end
kill $app; stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 160 | tail -1)
L="$N/out/plasmashell.log"
fail=0
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "the jewel opened the launcher"   'shell kind "launcher"' "$L"
check "keyboard back to the app after Esc"  'app typed "ax"' "$N/out/app.log"
check "Meta closed it and the keyboard came back" 'app typed "axy"' "$N/out/app.log"
check "opening cleared the desk (the app was minimized)" 'ATOM windows cleared Virtual-0 [1-9]' "$L"
check "down moved the focus a row"  'ATOM home tab 0 row 1' "$L"
check "tab switched to Apps"        'ATOM home tab 1' "$L"
check "typing opened the search"    'ATOM home search "f"' "$L"
after() { sed -n "/ATOM ## $2/,\$p" "$L" | grep -q -- "$3" && echo "ok   $1" || { echo "FAIL $1"; fail=1; }; }
between() { sed -n "/ATOM ## $2/,/ATOM ## $3/p" "$L" | grep -q -- "$4" && echo "ok   $1" || { echo "FAIL $1"; fail=1; }; }
between "its layers opened the Customize page" "customize \\[" "customize left" 'shell kind "customize"'
between "...all of it"                "customize \\[" "customize left" 'ATOM customize at \[\]'
between "...and Esc was the desktop again" "customize left" "meta after it" 'shell kind ""'
notbetween() { sed -n "/ATOM ## $2/,/ATOM ## $3/p" "$L" | grep -q -- "$4" && { echo "FAIL $1"; fail=1; } || echo "ok   $1"; }
notbetween "the wheel scrolled, it didn't walk the focus" "wheel down" "keys first" 'ATOM home tab 0 row 1'
after "the pointer moving took over"  "pointer on a tile" 'ATOM home input pointer'
after "...and focused what it rested on" "pointer on a tile" '(mouse)'
after "a key took it back"            "pointer still, keys" 'ATOM home input keys'
notbetween "...and the still pointer didn't grab it back" "pointer still, keys" "pad" '(mouse)'
after "the pad walked down"           "pad" 'ATOM home tab 0 row 1 .*(key)'
between "...and its Y opened the Customize page" "pad" "pad back" 'shell kind "customize"'
between "...and its B left it"        "pad back" "meta for the pad" 'shell kind ""'
after "a search opened by a controller brings the keyboard" "pad search" 'ATOM pad keyboard shown on'
after "...and takes it away again"     "pad search left" 'ATOM pad keyboard hidden'
between "a left click on bare space was seen" "left click, bare" "right click, bare" 'ATOM stage bare click left'
notbetween "...and didn't close the launcher" "left click, bare" "right click, bare" 'shell kind ""'
between "a right click there closed it"  "right click, bare" "meta reopens" 'shell kind ""'
after "the pad's B closed the launcher"  "pad closes" 'shell kind ""'
check "...and the keyboard came back"     'app typed "axyz"' "$N/out/app.log"
after "...and plasmashell lived on (it crashed here once)" "meta after the pad" 'shell kind "launcher"'
# the rows are really drawn at a later opening too (their fade's mask once came back empty: a launcher with no apps)
python3 -I - "$N/out/l-open.png" "$N/out/l-again.png" <<'P' && echo "ok   the tiles are there at a later opening" || { echo "FAIL a later opening shows no tiles"; fail=1; }
import sys
from PIL import Image, ImageStat
def busy(f):
    im = Image.open(f).convert("L")
    w, h = im.size
    return ImageStat.Stat(im.crop((int(w * .03), int(h * .33), int(w * .6), int(h * .85)))).stddev[0]
a, b = map(busy, sys.argv[1:])
print(f"     rows' contrast: first opening {a:.1f}, a later one {b:.1f}")
sys.exit(b < a * .6)
P
swap=$(grep -o 'ATOM home tab swap [0-9]*' "$L" | awk '{print $NF}' | sort -n | tail -1)
[ "${swap:-999}" -lt 200 ] && echo "ok   page switches are quick (slowest ${swap} ms)" || { echo "FAIL a page switch took ${swap} ms"; fail=1; }
grep -q "ATOM home apply" "$L" && { echo "FAIL something was applied"; fail=1; }
errs=$(grep -E "launcher|Stage|Home|Theme|Atom|Jewel|TopButton|DeskMap" "$L" | grep -E "Error|error:|TypeError|ReferenceError|Cannot|Unable|not a type|is not defined|Invalid property|no panel for" | sort -u | head -20)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
