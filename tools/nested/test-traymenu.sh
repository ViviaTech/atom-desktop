#!/bin/bash
# Where an app's tray menu opens (nested Plasma, an Atom bar at the main screen's scale; pretend apps from trayapp.py
# --menu): on the shell's sheet, over the icon that was clicked. From an icon on its own, from a row of the stacked
# apps' panel. The bar's stash holds a second status widget (as after taking one off on the Customize page): it must not
# answer for the one on the bar (its panels came out of the screen's left edge, 2026-12-22).
#   tools/nested/test-traymenu.sh      ATOM_NESTED_OUTPUTS=2: on the second screen's bar
# Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
cat > "$t/appletsrc" <<'A'
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=com.viviatech.bar
wallpaperplugin=org.kde.image

[Containments][1][Applets][2]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][Applets][4]
immutability=1
plugin=com.viviatech.status

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.clock

[Containments][1][Applets][7]
immutability=1
plugin=com.viviatech.status

[Containments][1][General]
AppletOrder=2;4;5;7
Layout={"version":1,"zones":{"start":[{"id":"a","items":[2],"props":{}}],"center":[],"end":[{"id":"status","items":[4],"props":{}},{"id":"clock","items":[5],"props":{}}]},"stash":[7]}

[Containments][10]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
A
# with ATOM_NESTED_OUTPUTS=2 the icons are tried on the second screen's bar (a bar that doesn't start at x 0)
if [ "${ATOM_NESTED_OUTPUTS:-1}" = 2 ]; then
    sed -e 's/^\[Containments\]\[1\]/[Containments][21]/; s/^\[Containments\]\[10\]/[Containments][30]/; s/^lastScreen=0/lastScreen=1/' \
        -e 's/\[Applets\]\[\([2457]\)\]/[Applets][4\1]/; s/^AppletOrder=.*/AppletOrder=42;44;45;47/' \
        -e '/^Layout=/{s/\[2\]/[42]/; s/\[4\]/[44]/; s/\[5\]/[45]/; s/\[7\]/[47]/}' "$t/appletsrc" > "$t/second"
    { echo; cat "$t/second"; } >> "$t/appletsrc"
fi
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=52\n' > "$N/config/plasmashellrc"
A="$N/out/app.log"
python3 "$REPO/tools/nested/sniwatcher.py" >> "$A" 2>&1 & watcher=$!
sleep 0.5
printf '\n[PlasmaViews][Panel 21]\nfloating=0\n\n[PlasmaViews][Panel 21][Defaults]\nthickness=52\n' >> "$N/config/plasmashellrc"
start_plasma 9
step() { mark "$1"; echo "## $1" >> "$A"; }
at() { grep -o "ATOM tray at $1 [0-9]* [1-9][0-9][0-9]* $2" "$L" | tail -1 | awk '{print $5, $6}'; }
row() { grep -o "ATOM news at app $1 [0-9]* [0-9]*" "$L" | tail -1 | awk '{print $6, $7}'; }
isl() { grep -o 'ATOM tray island [0-9]* [1-9][0-9][0-9]*' "$L" | tail -1 | awk '{print $4, $5}'; }
esc() { $F key 1 wait 900; }
python3 "$REPO/tools/nested/trayapp.py" trayalpha --menu >> "$A" 2>&1 & apps="$!"
sleep 3
P=$(at trayalpha stack)
step "lone";     $F move ${P:-1400 880} wait 300 click right wait 1500; shot m-lone
step "lone closed"; $F move 700 300 wait 200 move 702 302 wait 100 click wait 900
for a in traybeta traygamma; do
    python3 "$REPO/tools/nested/trayapp.py" $a --menu >> "$A" 2>&1 & apps="$apps $!"
    sleep 0.4
done
sleep 3
I=$(isl)
step "panel";    $F move ${I:-1400 880} wait 300 click wait 1500; shot m-panel
R=$(row trayalpha)
step "row menu"; $F move ${R:-800 700} wait 300 click right wait 1500; shot m-row
step "row closed"; $F move 700 300 wait 200 move 702 302 wait 100 click wait 900
step end
kill $apps $watcher; stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 90 | tail -1)
L="$N/out/plasmashell.log"
fail=0
# after step $1, the sheet with panel $2 came to rest within 2 px of being centred over its island, at a sane place
over() {
    line=$(awk -v m="## $1 " 'index($0, m) { on = 1; next } on && /ATOM ##/ { exit } on && /ATOM sheet at '"$2"' / { l = $0 } END { print l }' "$L")
    read -r x w isl <<< "$(echo "$line" | awk '{print $6, $8, $11}')"
    want=$(awk -v m="## $1 " '/ATOM tray at trayalpha/ && $7 > 100 { l = $0 } index($0, m) { print l; exit }' "$L" | awk '{print $6}')
    if [ -n "$line" ] && [ -n "$want" ] && [ $(( (x + w / 2 - isl) ** 2 )) -le 9 ] && [ $(( (isl - want % 1600) ** 2 )) -le 900 ]; then
        echo "ok   $3 (middle $((x + w / 2)), icon at $((want % 1600)))"
    else echo "FAIL $3: ${line:-no sheet} (icon at $want)"; fail=1; fi
}
over "lone" traymenu "an icon on its own opens its menu over it"
over "panel" notifications "the stack opens the apps' panel over it"
over "row menu" traymenu "a row's menu stays over the stack"
errs=$(grep -E "TypeError|ReferenceError|Binding loop|Cannot|is not defined" "$L" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
