#!/bin/bash
# The desktop's right-click menu (qml/Atom/DeskMenu.qml, Atom.Native's DesktopMenu) in a nested Plasma with two screens, a
# taskbar on the first only: Atom's entries are there, KDE's own go into "Plasma Options", each entry leads where it says
# (Settings is only logged: Shell.debug), and "Edit Taskbar…" isn't offered where there's no taskbar of Atom's.
#   tools/nested/test-deskmenu.sh [OUT_DIR]      (copies the log and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
applet() { printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' "$1" "$2"; }
desk() { printf '[Containments][%s]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=%s\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n\n[Containments][%s][Wallpaper][org.kde.image][General]\nImage=file://%s\n\n' "$1" "$2" "$1" "$wall"; }
{
printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n\n'
applet 2 com.viviatech.launcher
applet 3 com.atom.test.islanda
applet 4 com.viviatech.clock
printf '[Containments][1][General]\nAppletOrder=2;3;4\n\n'
desk 20 0
desk 21 1
} > "$t/appletsrc"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
start_plasma 9
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }
js 'locked = false; print("unlocked " + !locked)' >> "$N/out/app.log"; sleep 1
# the entry called $1 in the menu that's open, by keys: from the bottom up, where none is greyed out (those are skipped)
pick() {
    n=$(grep -o 'ATOM desktop menu opened \[.*\]' "$L" | tail -1 | sed 's/^ATOM desktop menu opened //' | python3 -c "
import json, sys
t = [x.replace('&', '') for x in json.load(sys.stdin) if x][::-1]
print(t.index(sys.argv[1]) + 1 if sys.argv[1] in t else 0)" "$1")
    echo "$1 is entry $n from the bottom" >> "$N/out/app.log"
    [ "${n:-0}" -gt 0 ] || { $F key 1 wait 300; return; }
    for _ in $(seq 1 "$n"); do $F key 103 wait 40; done
    $F key 28
}
mark "loaded"; shot loaded
mark "desktop";   $F move 900 400 click right wait 900; shot menu; $F key 1 wait 400
mark "plasma";    $F move 900 400 click right wait 700; pick "Plasma Options"; sleep 0.8; shot plasma; $F key 1 wait 200 key 1 wait 400
mark "settings";  $F move 900 400 click right wait 700; pick "Settings…"; sleep 0.8
mark "taskbar";   $F move 900 400 click right wait 700; pick "Edit Taskbar…"; sleep 2.8; shot taskbar; $F key 1 wait 900 key 1; sleep 1.5
mark "customize"; $F move 900 400 click right wait 700; pick "Customize…"; sleep 2.8; shot customize; $F key 1; sleep 1.5
mark "other";     $F move 2500 400 click right wait 900; shot other; $F key 1 wait 400
mark "bar";       $F move 900 880 click right wait 900; shot bar; $F key 1 wait 400
mark "end"
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(ATOM_NESTED_OUTPUTS=2 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 110 | tail -1)
python3 - "$N" <<'PY'
import json, re, sys
N = sys.argv[1]
log = open(f"{N}/out/plasmashell.log", errors="replace").read()
def phase(name):
    return next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(name + " ")), "")
def menu(name):
    m = re.findall(r"ATOM desktop menu opened (\[.*\])", phase(name))
    return [x.replace("&", "") for x in json.loads(m[-1])] if m else []
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)) if info and not ok else ""))
    fail |= not ok
ours = ["Customize…", "Edit Taskbar…", "Settings…"]
one, two = menu("desktop"), menu("other")
check("the desktop's menu has Atom's entries, together", any(one[i:i + 3] == ours for i in range(len(one))), one)
check("KDE's own are one step further", one[-1:] == ["Plasma Options"] and not [x for x in one if "Edit Mode" in x or "Desktop and Wallpaper" in x], one)
check("the folder's entries are still first", one[:1] == ["Create New"], one)
check("no taskbar of Atom's on the screen: none to edit", two and "Edit Taskbar…" not in two and "Settings…" in two, two)
check("Settings", "ATOM desktop menu settings Virtual-0" in phase("settings"), phase("settings")[:300])
check("Edit Taskbar opens the Customize page at that bar", 'ATOM customize at ["taskbar"]' in phase("taskbar"), phase("taskbar")[:400])
check("Customize opens it, with the desktop taken apart", 'ATOM customize at []' in phase("customize") and 'ATOM shell kind "customize" screen Virtual-0' in phase("customize"), phase("customize")[:400])
bad = [x for x in log.splitlines() if re.search(r"(DeskMenu|desktopmenu|DesktopMenu|com\.viviatech\.bar).*(Error|Warning|undefined|No such)", x)]
check("no errors of the menu's in the log", not bad, bad[:3])
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp -r "$N/out/." "$copy_to/"
exit $rc
