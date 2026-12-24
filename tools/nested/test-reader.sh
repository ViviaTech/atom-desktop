#!/bin/bash
# The desktop as a screen reader gets it (nested Plasma, tools/nested/reader.py: the tree and the announcements Orca reads):
# the bar's widgets, every panel, the message cards, the power page, the launcher in both styles and Atom Settings. Each
# panel's window has its name, everything that can be pressed says what it is, plain texts are read too, and the focus says
# where it goes when the keys move it. A second session beside it, with Atom's own taskbar and a throwaway home, does the
# look deck, the taskbar editor, the Theme page and Atom Manager. An accessibility bus of its own (its sockets in the scratch folder: never the user's).
#   tools/nested/test-reader.sh [OUTDIR]     exit 0 = all good (OUTDIR: every tree, as text)
set -u
here=$(cd "$(dirname "$0")" && pwd)
export ATOM_SETTINGS_BIN=${ATOM_SETTINGS_BIN:-$HOME/.local/bin/atom-settings}
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID="${ATOM_NESTED_ID:-reader}"     # (what it writes stays inside)
[ -x /usr/lib/at-spi-bus-launcher ] && python3 -c 'import gi; gi.require_version("Atspi", "2.0"); from gi.repository import Atspi' 2>/dev/null \
    || { echo "needs at-spi2-core and python-gobject" >&2; exit 2; }
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
{
    printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=org.kde.panel\nwallpaperplugin=org.kde.image\n\n'
    n=2; ids=""
    for p in com.viviatech.shell com.atom.test.probe com.viviatech.launcher com.viviatech.glimpse org.kde.plasma.panelspacer com.viviatech.sysstats com.viviatech.storage \
             com.viviatech.status com.viviatech.clock com.viviatech.session; do
        printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' $n $p
        [ $p = com.viviatech.glimpse ] && printf '[Containments][1][Applets][%s][Configuration][General]\nlaunchers=applications:org.kde.dolphin.desktop,applications:org.kde.konsole.desktop\n\n' $n
        ids="$ids${ids:+;}$n"; n=$((n + 1))
    done
    printf '[Containments][1][General]\nAppletOrder=%s\n' "$ids"
} > "$t/appletsrc"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
state=$HOME/.local/state/rice
cp "$("$REPO/tools/nested/main-palette.sh")" "$state/palette-Virtual-0.json"
mkdir -p -m 700 "$N/a11y"
ATSPI_DBUS_IMPLEMENTATION=dbus-daemon XDG_RUNTIME_DIR="$N/a11y" /usr/lib/at-spi-bus-launcher --launch-immediately > "$N/out/a11y.log" 2>&1 & bus=$!
export QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1
sleep 0.5
start_plasma 8
R="python3 $REPO/tools/nested/reader.py"
$R listen "$N/out/said.txt" 2> "$N/out/listen.log" & ear=$!
step() { mark "$1"; echo "## $1" >> "$N/out/said.txt"; }
look() { timeout 20 $R tree > "$N/out/tree-$1.txt" 2>&1; timeout 20 $R nameless > "$N/out/nameless-$1.txt" 2>&1; }
sheet() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post sheet "{\"kind\":\"$1\"}" >/dev/null 2>&1; }
$F move 800 300 wait 200
look bar
for k in quick control calendar clipboard gamekeeper stats storage; do
    step "$k"; sheet $k; $F wait 1700
    look $k
    case $k in
        control) $F key 108 wait 300 key 108 wait 300 key 106 wait 300 key 108 wait 400 ;;
        calendar) $F key 106 wait 400 ;;
        gamekeeper) $F key 108 wait 400 ;;
    esac
done
sheet ""; $F wait 900
step cards
notify-send -a "Signal" "Ana" "Are you coming tonight?" >/dev/null 2>&1; $F wait 1500; look cards
step apps; sheet apps; $F wait 1700; look apps; $F key 108 wait 300 key 108 wait 300; sheet ""; $F wait 900
step power
qdbus6 org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt.promptAll >/dev/null 2>&1; $F wait 1800; look power
$F key 106 wait 400 key 1 wait 1000
for s in simplified atom; do
    step "launcher $s"
    python3 "$REPO/rice.py" settings patch "{\"launcher\": {\"style\": \"$s\"}}" >> "$N/out/patch.log" 2>&1; sleep 2
    qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post sheet '{"kind":"launcher"}' >/dev/null 2>&1; $F wait 4500
    look "launcher-$s"; shot "launcher-$s"
    $F key 106 wait 600 key 108 wait 600 key 103 wait 400 key 103 wait 600
    $F type "dolphin" wait 1800; look "search-$s"
    $F key 1 wait 700 key 1 wait 1200 key 1 wait 1000
done
step end
kill $ear; stop_plasma
export ATOM_READER_APP=atom-settings
$R listen "$N/out/said-settings.txt" 2>> "$N/out/listen.log" & ear=$!
"$ATOM_SETTINGS_BIN" --width 1500 --height 860 atom_place > "$N/out/settings.log" 2>&1 & app=$!
$F wait 5500; look settings
$F key 106 wait 500 key 108 wait 400 key 108 wait 400 key 108 wait 500
kill $ear $app $bus
I
python3 - "$t" <<'PY'
import json, sys
from pathlib import Path
from PIL import Image
t = Path(sys.argv[1])
(t / "walls").mkdir()
Image.new("RGB", (1600, 900), (40, 60, 120)).save(t / "walls/sea.png")
ws = ["com.viviatech.launcher", "com.viviatech.status", "com.viviatech.clock", "com.atom.test.probe"]
zone = lambda i, n, **p: {"id": i, "items": n, "props": p}
layout = {"version": 1, "zones": {"start": [zone("go", [2], role="jewel")], "center": [], "end": [zone("probe", [5]), zone("status", [3]), zone("time", [4])]}, "stash": []}
out = ["[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n"]
out += [f"[Containments][1][Applets][{2 + i}]\nimmutability=1\nplugin={w}\n" for i, w in enumerate(ws)]
out += [f"[Containments][1][General]\nAppletOrder=2;3;4;5\nLayout={json.dumps(layout, separators=(',', ':'))}\nStyle=islands\n",
        "[Containments][20]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=0\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n"]
(t / "appletsrc2").write_text("\n".join(out))
PY
cat > "$t/inner2.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/deck.sh"
deck_home
mkdir -p -m 700 "$N/a11y"
ATSPI_DBUS_IMPLEMENTATION=dbus-daemon XDG_RUNTIME_DIR="$N/a11y" /usr/lib/at-spi-bus-launcher --launch-immediately > "$N/out/a11y.log" 2>&1 & bus=$!
export QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1
sleep 0.5
start_plasma 8
R "$HOME/Pictures/Wallpapers/sea.png" --screen all; settled 1.5
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript 'locked = false' >/dev/null
Rd="python3 $REPO/tools/nested/reader.py"
$Rd listen "$N/out/said.txt" 2> "$N/out/listen.log" & ear=$!
step() { mark "$1"; echo "## $1" >> "$N/out/said.txt"; }
look() { timeout 20 $Rd tree > "$N/out/tree-$1.txt" 2>&1; timeout 20 $Rd nameless > "$N/out/nameless-$1.txt" 2>&1; }
K() { local k; for k; do $F key "$k" wait 420; done; }
post() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post "$1" "{$2\"at\":$(date +%s)}" >/dev/null; }
$F move 800 300 wait 200
# (Tab 15, Enter 28, Esc 1, Up 103, Left 105, Right 106, Down 108)
step deck; deck taskbar; sleep 2.5; look deck; K 106 108 106; sleep 0.6
step fine; K 108 108 108 108 108 108; look fine; K 106 106 28 106; sleep 0.5; K 28 106 28 106; sleep 0.5; K 28 1; sleep 1.2
step editor; R bar edit; sleep 3; look editor; K 106 103 103 15 108; sleep 0.4; look choices
step shelf; K 1 105 105 105 103 103 108; sleep 0.4; look shelf; K 1 1 1; sleep 1.5
for s in desktop walls lock; do
    step "theme $s"; post themeOpen "\"tab\":\"$s\","; qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; sleep 4
    look "theme-$s"; K 106 108 106; sleep 0.5; look "theme-$s-2"; K 1 1 1; sleep 1.5
done
step manager; post managerOpen '"sec":"updates",'; qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; sleep 4
look manager; K 108 106; K 1 1 1
kill $ear; stop_plasma; kill $bus
I
chmod +x "$t/inner.sh" "$t/inner2.sh"
export WALLS="$t/walls" ID=$ATOM_NESTED_ID
ATOM_NESTED_ID="$ID-2" "$here/run.sh" --plasma "$t/appletsrc2" "$t/inner2.sh" 190 > "$t/second" & second=$!
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 190 | tail -1)
wait $second; N2=$(tail -1 "$t/second")
L="$N/out/plasmashell.log"; L2="$N2/out/plasmashell.log"
for n in "$N2"/out/{tree,nameless}-*.txt; do cp "$n" "$N/out/"; done
cat "$N2/out/said.txt" >> "$N/out/said.txt"
[ -n "${1:-}" ] && { mkdir -p "$1"; cp "$N"/out/*.txt "$N"/out/*.png "$1"/ 2>/dev/null; }
fail=0
ok() { if "${@:2}"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
has() { grep -qE -- "$2" "$N/out/tree-$1.txt"; }
said() { sed -n "/^## $1\$/,/^## /p" "$N/out/said.txt" | grep -qE -- "$2"; }
ok "the bar's widgets have names"                  has bar 'button "Apps"'
ok "so do the parts of the status island"          has bar 'button "Control Center, '
ok "a pinned app says its name and state"           has bar 'button "Dolphin" \(Not running\)'
ok "the control center's window is called that"    has control 'frame "Control Center"'
ok "a widget's own panel has its widget's name"    has stats 'frame "System"'
ok "a panel's plain texts are read"                has calendar "label \"$(date +%Y)\""
ok "a day says its date and what's on it"          has calendar 'button "[A-Za-z]+, [0-9]+ [A-Za-z]+ [0-9]{4}, today'
ok "the clipboard's field has a name"              has clipboard 'text "Search what you copied"'
ok "the system panel's numbers are read"           has stats 'label "[0-9]+%'
ok "the power page's buttons have names"           has power 'button "Shut [Dd]own"'
ok "the simplified launcher's pages and apps"      has launcher-simplified 'page tab "Games"'
ok "the atom launcher's pages"                     has launcher-atom 'page tab "Games"'
ok "what's found is read"                          has search-simplified 'list item "Dolphin"'
ok "what's found is read (atom)"                   has search-atom 'button "Dolphin"'
ok "the keys' focus says where it is"              said control 'say .+, (button|slider|switch)'
ok "the calendar says the day it goes to"          said calendar 'say [A-Za-z]+, [0-9]+ [A-Za-z]+ [0-9]{4}'
ok "a message is read as it comes"                 said cards 'say Signal\. Ana\. Are you coming tonight'
ok "the power page says its choice"                said power 'say .+, button'
ok "the simplified launcher says what the keys are on" said 'launcher simplified' 'say .+, [0-9]+ of [0-9]+'
ok "and what a search found"                       said 'launcher simplified' 'say Dolphin'
ok "the atom launcher too"                         said 'launcher atom' 'say .+, [0-9]+ of [0-9]+'
ok "and what a search found (atom)"                said 'launcher atom' 'say Dolphin'
ok "Atom Settings' switches have names and states"  has settings 'check box "Public holidays in the calendar".* \[on\]'
ok "its texts are read"                            has settings 'label "Weather'
ok "its keys' focus says where it is"              grep -qE 'say .+, (button|text field|switch, on|chosen|page)' "$N/out/said-settings.txt"
ok "the look deck's window is called that"          has deck "frame \"The desktop's look\""
ok "its surfaces, questions and answers"           has deck 'page tab "Taskbar"'
ok "an answer says what it is and if it's in use"  has deck 'radio button "Islands" \(.+\).*\[on\]'
ok "the keys' answer is said"                      said deck 'say [A-Z].+\. .+'
ok "a fine tune says its name and value"           has fine '(slider|check box|combo box) "[A-Z].+" \(.+\)'
ok "and what the keys do to it"                    said fine 'say .+, slider\. .+'
ok "the taskbar editor's window is called that"    has editor 'frame "Edit the taskbar"'
ok "its buttons and its islands"                   has editor 'button "Done"'
ok "what the keys are on, and where it is"         said editor 'say .+\. In .+, at the (start|centre|end)'
ok "its choices"                                   said editor 'say Choices\. Bar'
ok "a widget on the shelf says what it's for"      has shelf 'button "[A-Z].+" \(.+\)'
ok "the Theme page's parts have names"             has theme-desktop 'page tab "Wallpapers"'
ok "a size on it says its number"                  has theme-desktop '(slider|button|radio button) "[A-Z]'
ok "its focus says where it is"                    said 'theme desktop' 'say .+, (button|slider|choice|switch)'
ok "Atom Manager's too"                            has manager 'page tab "Updates"'
ok "nothing without a name that can be pressed"    test -z "$(cat "$N"/out/nameless-*.txt; grep -oh 'ATOM reader silent.*' "$L" "$L2" | sort -u)"
cat "$N"/out/nameless-*.txt | sort -u; grep -oh 'ATOM reader silent.*' "$L" "$L2" | sort -u
errs=$(grep -E "TypeError|ReferenceError|is not defined|Could not set|Binding loop" "$L" "$L2" "$N/out/settings.log" | grep -iE "atom|rice|viviatech" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
