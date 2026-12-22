#!/bin/bash
# Which windows Atom puts away and who gets the keyboard back (qml/Atom/Windows.qml), in a nested Plasma with two screens
# and two virtual desktops: the launcher puts away only the windows of its screen's current desktop, and closing it never
# switches desktop; an app on the other screen gets the keyboard back after the launcher or a panel; the windows come back
# when plasmashell ends with the launcher open. ATOM_STYLE=atom: with Atom's launcher. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
panel() {   # panel containment $1 on screen $2, applets from $1*10
    local c=$1 s=$2 a=$(( $1 * 10 ))
    cat <<A
[Containments][$c]
activityId=
formfactor=2
immutability=1
lastScreen=$s
location=4
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][$c][Applets][$((a+1))]
immutability=1
plugin=com.viviatech.launcher

[Containments][$c][Applets][$((a+2))]
immutability=1
plugin=com.viviatech.glimpse

[Containments][$c][Applets][$((a+3))]
immutability=1
plugin=org.kde.plasma.panelspacer

[Containments][$c][Applets][$((a+4))]
immutability=1
plugin=com.atom.test.islanda

[Containments][$c][Applets][$((a+5))]
immutability=1
plugin=com.viviatech.shell

[Containments][$c][General]
AppletOrder=$((a+1));$((a+2));$((a+3));$((a+4));$((a+5))

A
}
desk() {    # a desktop per screen: without them Plasma puts both panels on the first screen
    printf '[Containments][%s]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=%s\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n\n' "$1" "$2"
}
{ panel 1 0; panel 2 1; desk 3 0; desk 4 1; } > "$t/appletsrc"
for w in A B C; do
cat > "$t/app$w.qml" <<Q
import QtQuick
import QtQuick.Window
Window {
    visible: true; width: 600; height: 300; title: "user app $w"; color: "#203040"
    TextInput { anchors.fill: parent; anchors.margins: 20; focus: true; color: "white"; font.pixelSize: 30
        onTextChanged: console.warn("ATOM-TEST app$w typed", JSON.stringify(text)) }
}
Q
done
cat > "$t/inner.sh" <<I
#!/bin/bash
source "\$ATOM_NESTED/env.sh"
export QML_XHR_ALLOW_FILE_WRITE=1       # as the live shell has it
A="\$N/out/app.log"
mkdir -p "\$N/state/rice"
printf '%s\n' "${ATOM_STYLE:-simplified}" > "\$N/config/atom-test-style"
kw() { python3 -c "import sys; sys.path.insert(0, sys.argv[2]); from atom import kwinscript; print(kwinscript.run(sys.argv[1], answer=True))" "\$1" "\$REPO"; }
step() { mark "\$1"; echo "## \$1" >> "\$A"; }
# every app's state, the desktop in use on the left, the app with the keyboard
state() { echo "\$1: \$(kw "const apps = workspace.windowList().filter(w => w.caption.startsWith('user app')).sort((a, b) => a.caption < b.caption ? -1 : 1); answer(apps.map(w => w.caption.slice(-1) + (w.minimized ? '-' : '+')).join('') + ' desktop ' + (workspace.desktops.indexOf(workspace.currentDesktop) + 1) + ' keys ' + (workspace.activeWindow ? workspace.activeWindow.caption.slice(-1) : '?'))")" >> "\$A"; }
qdbus6 org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager.createDesktop 1 two
start_plasma 8
\$F move 800 450 wait 200;  qml6 "$t/appA.qml" >> "\$A" 2>&1 & a=\$!; sleep 1.5
\$F move 800 450 wait 200;  qml6 "$t/appC.qml" >> "\$A" 2>&1 & c=\$!; sleep 1.5
\$F move 2400 450 wait 200; qml6 "$t/appB.qml" >> "\$A" 2>&1 & b=\$!; sleep 1.5
kw "for (const w of workspace.windowList()) if (w.caption == 'user app C') w.desktops = [workspace.desktops[1]]; answer('')"
sleep 0.5
at() { grep -o "ATOM island \$1 at [0-9]* [0-9]* on .*" "\$L" | awk '\$5 < 1600 {print \$5, \$6}' | tail -1; }
J=\$(at launcher); P=\$(at demo)
step "launcher over A";    \$F move 800 450 click wait 300 type "a" wait 300 move \$J click wait 1800; state open
step "closed";             \$F key 1 wait 1000; state closed; \$F type "a" wait 300
step "launcher, B types";  \$F move 2400 450 click wait 300 type "b" wait 300 move \$J click wait 1800 key 1 wait 1000; state launcher; \$F type "b" wait 300
step "panel, B types";     \$F move 2400 450 click wait 300 move \$P click wait 1200; shot w-panel; \$F key 1 wait 1000; state panel; \$F type "b" wait 300
step "a click elsewhere";  \$F move 2400 450 click wait 300 move \$P click wait 1200 move 800 450 click wait 700; state clicked
step "plasma ends";        \$F move 800 450 click wait 300 move \$J click wait 1800; state before
kill -9 \$PLASMA_PID; stop_plasma; start_plasma 9; state after
step end
kill \$a \$b \$c; stop_plasma
I
chmod +x "$t/inner.sh"
N=$(ATOM_NESTED_OUTPUTS=2 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 150 | tail -1)
L="$N/out/plasmashell.log" A="$N/out/app.log"
fail=0
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1: $(grep -m1 "^${2%%:*}:" "$3")"; fail=1; fi; }
check "the launcher put away A only (C is on another desktop)" "open: A-B+C+ desktop 1" "$A"
check "A came back with the keyboard, on the same desktop" "closed: A+B+C+ desktop 1 keys A" "$A"
check "B, on the other screen, got the keyboard back from the launcher" "launcher: A+B+C+ desktop 1 keys B" "$A"
check "and from a panel" "panel: A+B+C+ desktop 1 keys B" "$A"
check "and what was typed went there" 'appB typed "bbb"' "$A"
check "a window clicked while a panel is open keeps the keyboard" "clicked: A+B+C+ desktop 1 keys A" "$A"
check "plasmashell ended with the launcher open" "before: A-B+C+" "$A"
check "and A came back when it started again" "after: A+B+C+ desktop 1" "$A"
errs=$(grep -E "Windows|Stage|Atom" "$L" | grep -E "Error|TypeError|ReferenceError|Cannot|Unable|not a type|is not defined|Invalid property|Binding loop" | sort -u | head -20)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
