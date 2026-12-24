#!/bin/bash
# The desktop as a screen reader gets it (nested Plasma, tools/nested/reader.py: the tree and the announcements Orca reads):
# the bar's widgets, every panel, the message cards, the power page, the launcher in both styles and Atom Settings. Each
# panel's window has its name, everything that can be pressed says what it is, plain texts are read too, and the focus says
# where it goes when the keys move it. An accessibility bus of its own (its sockets in the scratch folder: never the user's).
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
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 190 | tail -1)
L="$N/out/plasmashell.log"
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
ok "nothing without a name that can be pressed"    test -z "$(cat "$N"/out/nameless-*.txt; grep -o 'ATOM reader silent.*' "$L" | sort -u)"
cat "$N"/out/nameless-*.txt | sort -u; grep -o 'ATOM reader silent.*' "$L" | sort -u
errs=$(grep -E "TypeError|ReferenceError|is not defined|Could not set|Binding loop" "$L" "$N/out/settings.log" | grep -iE "atom|rice|viviatech" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
