#!/bin/bash
# Atom Pad's input method (pkg/atom-pad-im) as the nested KWin's: what the controller daemon hands it lands in the
# focused text field, accents and all, and any other program on the bus is refused. Builds it into a scratch folder.
# Exit 0 = all good.
set -u
unset ATOM_NESTED_LOCK             # (with it the input method doesn't come up)
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
ATOM_PAD_IM_DEST="$t/bin" "$repo/pkg/atom-pad-im/build.sh" >/dev/null || exit 1
printf '[Desktop Entry]\nType=Application\nName=Atom Pad\nExec=%s\nX-KDE-Wayland-VirtualKeyboard=true\n' "$t/bin/atom-pad-im" > "$t/im.desktop"
cat > "$t/app.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true; width: 600; height: 300
    TextInput { anchors.fill: parent; focus: true; onTextChanged: console.warn("typed", text) }
}
Q
cat > "$t/daemon.py" <<'P'
"""Commit from a program that owns the daemon's name, or from one that doesn't."""
import sys
import dbus
import dbus.service
bus = dbus.SessionBus()
if sys.argv[1] == "daemon":
    name = dbus.service.BusName("org.viviatech.AtomPad", bus)
im = bus.get_object("org.viviatech.AtomPadIM", "/IM", introspect=False)
try:
    print(sys.argv[1], "typed" if im.Commit(sys.argv[2], dbus_interface="org.viviatech.AtomPadIM") else "no field")
except dbus.DBusException as e:
    print(sys.argv[1], e.get_dbus_name())
P
cat > "$t/inner.sh" <<I
#!/bin/bash
source "\$ATOM_NESTED/env.sh"
unset QT_IM_MODULE
kwriteconfig6 --notify --file kwinrc --group Wayland --key InputMethod "$t/im.desktop"
sleep 1.5
qml6 "$t/app.qml" > "\$N/out/app.log" 2>&1 & a=\$!
sleep 2; \$F move 800 450 click wait 500
python3 "$t/daemon.py" stranger nope >> "\$N/out/calls.log" 2>&1
python3 "$t/daemon.py" daemon "ação ß" >> "\$N/out/calls.log" 2>&1
sleep 0.5
kill \$a
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" "$t/inner.sh" 40 | tail -1)
fail=0
check() { if grep -qF -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "a stranger's text is refused"              "stranger org.freedesktop.DBus.Error.AccessDenied" "$N/out/calls.log"
check "the daemon's goes in"                      "daemon typed" "$N/out/calls.log"
check "...and lands in the field, letter for letter" "typed ação ß" "$N/out/app.log"
if grep -q nope "$N/out/app.log"; then echo "FAIL the stranger's text landed too"; fail=1; fi
[ $fail = 0 ] || { cat "$N/out/calls.log" "$N/out/app.log"; tail -5 "$N/out/kwin.log"; }
echo "logs: $N/out"
exit $fail
