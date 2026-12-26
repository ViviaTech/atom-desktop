#!/bin/bash
# The Control Center's Wi-Fi, Bluetooth and VPN pages, for real: a nested Plasma whose system bus is the test's own, with a
# stand-in NetworkManager and BlueZ on it (radios.py), so networks are really joined and devices really paired, and nothing
# reaches this machine's radios. By the keys: a network with a wrong password (it says so, asks again, and forgets the network it
# made), then the right one; an open one with one press; a hidden one; a device found, paired and connected, and one that doesn't
# answer; a VPN; then a computer with its Wi-Fi off, and arranging the switches (only logged: nothing is saved). Three sessions
# side by side.
#   tools/nested/test-radios.sh [OUTDIR]          exit 0 = all good
set -u
here=$(cd "$(dirname "$0")" && pwd)
out=$(realpath -m "${1:-}")
t=$(mktemp -d)
b="${XDG_RUNTIME_DIR:-/tmp}/atom-nested-radios-$$"; mkdir -p "$b"
trap 'rm -rf "$t" "$b"' EXIT
cat > "$t/bus.conf" <<'C'
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
C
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

[Containments][11]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
case "${DBUS_SYSTEM_BUS_ADDRESS:-}" in *atom-nested-radios*) ;; *) echo "not on the test's own system bus" >&2; exit 2;; esac
dbus-daemon --config-file="$BUSCONF" --address="$DBUS_SYSTEM_BUS_ADDRESS" --nofork > "$N/out/bus.log" 2>&1 & bus=$!
sleep 0.4
python3 "$REPO/tools/nested/radios.py" $RADIOS > "$N/out/radios.log" 2>&1 & radios=$!
echo stand-in > "$XDG_CONFIG_HOME/atom-test-radios"
sleep 0.6
start_plasma 8
for i in $(seq 40); do grep -q 'ATOM island control at' "$L" && break; sleep 0.3; done
C=$(grep -o 'ATOM island control at [0-9]* [0-9]*' "$L" | awk '{print $5, $6}' | tail -1); [ -n "$C" ] || C="1560 877"
step() { mark "$1"; echo "## $1" >> "$N/out/radios.log"; }
UP=103; DOWN=108; LEFT=105; RIGHT=106; TAB=15; ESC=1; MENU=127; ENTER=28
key() { local k; for k in "$@"; do $F key $k wait 260; done; }
# to LABEL: walk the focus to it (down, then up)
to() {
    local i way=$DOWN
    for i in $(seq 24); do
        grep 'ATOM control focus' "$L" | tail -1 | grep -qF "\"$1\"" && return 0
        [ "$i" = 12 ] && way=$UP
        $F key $way wait 130
    done
    echo "no way to $1" >> "$N/out/radios.log"; return 1
}
# the pencil, first of the small buttons in the top row (which of them Up comes to goes by what's under them)
arrange() {
    local i
    for i in $(seq 14); do $F key $UP wait 130; done
    for i in $(seq 6); do grep 'ATOM control focus' "$L" | tail -1 | grep -qF '"Arrange"' && return 0; $F key $LEFT wait 130; done
    echo "no way to Arrange" >> "$N/out/radios.log"
}
source "$STEPS"
kill $radios $bus; stop_plasma
I
cat > "$t/joins.sh" <<'I'
$F move $C wait 1200 click wait 1500;            shot main
step "wifi page";      key $DOWN; to Wi-Fi; key $MENU; $F wait 700;        shot wifi
step "wrong password"; to "Casa da Ana"; key $ENTER; $F wait 300 type "letmein11" wait 300; shot wifi-password; key $ENTER; $F wait 300; shot wifi-connecting; $F wait 2600; shot wifi-wrong
step "right password"; $F type "letmein22" wait 100; key $ENTER; $F wait 2200;  shot wifi-joined
step "open network";   to "Praia Hotel"; key $ENTER; $F wait 2000
step "hidden network"; to "Hidden network"; key $ENTER; $F wait 300 type "Attic" wait 100; key $ENTER; $F type "letmein22" wait 200; shot wifi-hidden; key $ENTER; $F wait 2400; shot wifi-after
step end
I
cat > "$t/pairs.sh" <<'I'
$F move $C wait 1200 click wait 1500
step "bluetooth page"; key $DOWN; to Bluetooth; key $MENU; $F wait 600; shot bt
step "bt add";         to "Add a device"; key $ENTER; $F wait 2000; shot bt-found
step "bt pair";        to "Pixel Buds"; key $ENTER; $F wait 500; shot bt-pairing; $F wait 2300; shot bt-paired
step "bt pair bad";    to "Old Speaker"; key $ENTER; $F wait 1800; shot bt-bad
step "vpn";            key $ESC; $F wait 400; to "Night light"; key $RIGHT $MENU; $F wait 500; to Work; key $ENTER; $F wait 1800; shot vpn; key $ESC; $F wait 500; shot main-2
step end
I
cat > "$t/silent.sh" <<'I'
$F move $C wait 1200 click wait 1500;            shot silent-main
step "bluetooth page"; key $DOWN; to Bluetooth; key $MENU; $F wait 600; shot silent-bt
step "bt sound";       to "WH-1000XM5"; key $ENTER; $F wait 2200; shot silent-back
step end
I
cat > "$t/off.sh" <<'I'
$F move $C wait 1200 click wait 1500;            shot off-main
step "wifi off";       key $DOWN; to Wi-Fi; key $MENU; $F wait 700;        shot off-wifi
step "turn on";        to "Turn on"; key $ENTER; $F wait 2500;             shot off-on
step "bluetooth off";  key $ESC; $F wait 400; to Bluetooth; key $MENU; $F wait 600; shot off-bt
step "arrange";        key $ESC; $F wait 400; arrange; $F wait 700; shot off-hint; key $ENTER; $F wait 600; to "Night light"; key $MENU $UP; $F wait 200; shot off-arrange; key $ENTER; to "HDR"; key $ENTER; $F wait 900; key $ESC; $F wait 500; shot off-arranged
step end
I
run() {     # NAME STEPS RADIOS...
    local n=$1 s=$2; shift 2
    DBUS_SYSTEM_BUS_ADDRESS="unix:path=$b/$n" BUSCONF="$t/bus.conf" STEPS="$t/$s.sh" RADIOS="$*" ATOM_NESTED_ID="$n" \
        "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 110 2>/dev/null | tail -1 > "$t/$n.dir"
}
chmod +x "$t/inner.sh"
run joins joins --vpn & sleep 1
run pairs pairs --vpn & sleep 1
run off off --off --bare & sleep 1
run silent silent --silent & wait
fail=0
[ -n "$out" ] && mkdir -p "$out"
for n in joins pairs off silent; do
    N=$(cat "$t/$n.dir"); [ -n "$out" ] && cp "$N"/out/*.png "$out"/ 2>/dev/null
    [ -n "$out" ] && { cp "$N/out/radios.log" "$out/$n-radios.log"; cp "$N/out/plasmashell.log" "$out/$n-shell.log"; }
    errs=$(grep -E "Control|Networks|Devices|Arrange|Pillar|Round|PanelRow|Field|Push|parts/|Atom" "$N/out/plasmashell.log" | grep -v "Solid::Backends" | grep -E "Error|Cannot|Unable|not a type|is not defined|Could not set|Binding loop|Invalid property|no panel for" | sort -u | head)
    [ -n "$errs" ] && { echo "$n: $errs"; fail=1; }
done
J="$(cat "$t/joins.dir")/out" B="$(cat "$t/pairs.dir")/out" O="$(cat "$t/off.dir")/out" Q="$(cat "$t/silent.dir")/out"
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "a wrong password was tried" "join 'Casa da Ana'.*wrong password" "$J/radios.log"
check "it says so" 'ATOM control wifi failed Casa da Ana.*check the password' "$J/plasmashell.log"
check "the network it made is forgotten" "forget 'Casa da Ana'" "$J/radios.log"
check "the right password joins it" "connected 'Casa da Ana'" "$J/radios.log"
check "an open network takes one press" "connected 'Praia Hotel'" "$J/radios.log"
check "a hidden network joins by its name" "connected 'Attic'" "$J/radios.log"
check "a new device pairs" "ATOM control bt paired Pixel Buds" "$B/plasmashell.log"
check "one that doesn't answer says so" "ATOM control bt failed Old Speaker" "$B/plasmashell.log"
check "headphones without their sound are told apart" "ATOM control bt WH-1000XM5 has no sound" "$Q/plasmashell.log"
check "a press brings the sound back, and disconnects nothing" "bt sound 'WH-1000XM5'" "$Q/radios.log"
if grep -q "bt disconnect" "$Q/radios.log"; then echo "FAIL it was disconnected"; fail=1; fi
check "...and it's there again" "ATOM control bt WH-1000XM5 has its sound" "$Q/plasmashell.log"
check "a VPN comes up" "connected 'Work'" "$B/radios.log"
check "a button that is only an icon says its name" 'ATOM control hint "Arrange"' "$O/plasmashell.log"
check "a switch moves up, another is hidden" 'ATOM settings run {"control":{"order":."night","dnd".*"hidden":."hdr".' "$O/plasmashell.log"
check "Turn on switches Wi-Fi on" "set WirelessEnabled 1" "$O/radios.log"
echo "logs: $J $B $O $Q"
exit $fail
