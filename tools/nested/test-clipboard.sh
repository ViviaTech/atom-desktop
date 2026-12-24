#!/bin/bash
# The clipboard's history panel (nested Plasma; Meta+V opens it live, here a test island does): Klipper runs
# without the stock clipboard applet, copies show up (a picture as a picture), Enter makes one the clipboard again. The arrows
# walk the list, Ctrl+P pins a line, Delete and "Clear history" take back what they did for a few seconds, and never the
# pinned ones. Exit 0 = all good.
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
plugin=com.atom.test.islandc

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.shell

[Containments][1][General]
AppletOrder=2;3;4;5
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[General]\nIgnoreImages=false\n' > "$N/config/klipperrc"
start_plasma 7
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
for i in $(seq 30); do grep -q "island a at" "$L" && break; sleep 0.3; done
C=$(grep -o 'ATOM island clipboard at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $5, $6}')
[ -n "$C" ] || C="1540 877"
step() { mark "$1"; echo "## $1" >> "$N/out/app.log"; }
step "copy";           echo -n "first copy" | wl-copy; sleep 0.6; echo -n "https://example.org/second" | wl-copy; sleep 0.6; echo -n "third: the latest" | wl-copy; sleep 0.8
step "focus app";      $F move 800 450 click wait 300 type "a" wait 300
step "open clipboard"; $F move $C click wait 1200; shot cb-open
step "search";         $F type "first" wait 600; shot cb-search
step "take it";        $F key 28 wait 700
echo "pasted: $(timeout 2 wl-paste 2>&1)" >> "$N/out/app.log"
step "type b";         $F move 800 450 click wait 300 type "b" wait 300
step "copy a picture"; magick -size 320x200 gradient:orange-purple "$N/pic.png"; wl-copy -t image/png < "$N/pic.png"; sleep 0.8; echo -n "the very last" | wl-copy; sleep 0.6
step "walk";           $F move $C click wait 1000 move 800 200 wait 100 key 108 wait 200 key 108 wait 400; shot cb-walk
step "pin";            $F keydown 29 key 25 keyup 29 wait 600; shot cb-pin
step "delete";         $F key 108 wait 200 key 111 wait 600; shot cb-deleted
step "undo";           $F keydown 29 key 44 keyup 29 wait 600
step "nothing";        $F type "firstzzz" wait 600; shot cb-nothing; $F key 1 wait 900
step "clear";          $F move $C click wait 1000
at=$(grep -o 'ATOM clipboard shows .* corner [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $(NF-1), $NF}')
$F move $at wait 200 click wait 700; shot cb-clear
step "close";          $F key 1 wait 900
step "open after";     $F move $C click wait 1000; shot cb-after; $F key 1 wait 500
step end
kill $app; stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 120 | tail -1)
L="$N/out/plasmashell.log"
fail=0
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "the island opened the clipboard"     'shell kind "clipboard"' "$L"
check "Enter made the match the clipboard"  'pasted: first copy' "$N/out/app.log"
check "keyboard back to the app"           'app typed "ab"' "$N/out/app.log"
python3 - "$L" <<'PY' || fail=1
import json, re, sys
log, bad = open(sys.argv[1], errors="replace").read(), 0
part = lambda name: next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(name + " ")), "")
def shows(name):
    said = re.findall(r"ATOM clipboard shows (\[.*\]) at (-?\d+)", part(name))
    return (json.loads(said[-1][0]), int(said[-1][1])) if said else ([], -1)
def check(ok, what, more):
    global bad
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"   {more}"))
    bad |= not ok
five = ["the very last", "picture", "first copy", "third: the latest", "https://example.org/second"]
check(shows("walk") == (five, 2), "the arrows walk the list, a picture is one", shows("walk"))
check(shows("pin") == (["*first copy", *(x for x in five if x != "first copy")], 0), "Ctrl+P pins the line, on top, the highlight with it", shows("pin"))
gone = len(shows("delete")[0]) == 4 and 'says "Removed"' in part("delete")
check(gone and len(shows("undo")[0]) == 5, "Delete forgets a line, Ctrl+Z brings it back", (shows("delete"), shows("undo")))
check(shows("nothing")[0] == [], "a search that finds nothing", shows("nothing"))
check('says "History cleared"' in part("clear") and shows("clear")[0] == ["*first copy"], "clearing leaves the pinned lines", shows("clear"))
check(shows("open after")[0] == ["*first copy"], "closed, it's gone for good", shows("open after"))
sys.exit(bad)
PY
errs=$(grep -E "Clipboard|clipboard|Notify|Atom" "$L" | grep -E "Error|TypeError|ReferenceError|Cannot|Unable|not a type|is not defined|Could not set|Binding loop|Invalid property|no panel for" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
