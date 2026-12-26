#!/bin/bash
# What a search finds and opens, in both launcher styles side by side, one of them in Portuguese: the web once and last, a
# keyword kept beside it, a word nothing answers to, what's on the clipboard, Atom's own places (the clipboard opens its panel, Wallpaper its place on the Customize page),
# Esc on a page that was opened from outside the launcher, the menu's categories told by their icons, not their names, and
# the names round the one in focus in Atom's (a click opens one).
# Nothing found is ever opened but Atom's own places. Exit 0 = all good.
#   tools/nested/test-search.sh [OUT_DIR]      (copies the logs and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
out=${1:-$t/out}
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
plugin=com.viviatech.shell

[Containments][1][Applets][4]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.status

[Containments][1][General]
AppletOrder=2;3;4;5
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
[ "$T_STYLE" = simplified ] && export LANGUAGE=pt_PT LANG=pt_PT.UTF-8
echo "$T_STYLE" > "$N/config/atom-test-style"
start_plasma 8
ask() { qdbus6 org.kde.krunner /App org.kde.krunner.App.query "$1"; }
page() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post "$1" "{\"sec\":\"updates\",\"at\":$(date +%s)}"
         qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; }
mark hello;    ask hello; sleep 2.2; shot s-hello
mark keyword;  ask "gh: atom"; sleep 1.5; shot s-keyword
mark nothing;  ask z; sleep 0.8; ask zzzqqq; sleep 2; shot s-nothing
mark down;     ask a; sleep 1.5; $F key 108 wait 120 key 108 wait 120 key 108 wait 400; shot s-down
mark pasted;   echo -n "firefox and more" | wl-copy; sleep 0.8; qdbus6 org.kde.krunner /App org.kde.krunner.App.displayWithClipboardContents; sleep 1.5
mark place;    ask clipb; sleep 1.5; shot s-place; $F key 28 wait 1600; shot s-clipboard; $F key 1 wait 900
mark look;     ask wallpaper; sleep 1.5; shot s-place-look; $F key 28 wait 2600; shot s-look
mark lookesc;  $F key 1 wait 900 key 1 wait 1400
mark manager;  page managerOpen; sleep 2.6; shot s-manager; $F key 1 wait 700 key 1 wait 1400
mark launcher; qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; sleep 1.8; $F key 106 wait 500; shot s-hints
mark inside;   $F type clipboard wait 1500; shot s-inside
if [ "$T_STYLE" = atom ]; then     # the ring reads as a list: the second result, then a click on the first one's name
    mark names; $F key 108 wait 900; shot s-names
    at=$(grep -o 'ATOM names .* of -1 [^|]* at [0-9]* [0-9]*' "$L" | tail -1 | grep -o '[0-9]* [0-9]*$')
    mark nameclick; $F move ${at:-5 5} wait 300 click wait 1600; shot s-nameclick
fi
$F key 1 wait 400 key 1 wait 600 key 1 wait 900
mark end
stop_plasma
I
chmod +x "$t/inner.sh"
run() {
    local n
    n=$(T_STYLE=$1 ATOM_NESTED_ID=$1 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 120 | tail -1)
    mkdir -p "$out/$1" && cp "$n"/out/* "$out/$1/"
}
run atom & sleep 1; run simplified & wait
python3 - "$out" <<'PY'
import json, re, sys
fail = 0
def check(ok, what, more=""):
    global fail
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"   {more}"))
    fail |= not ok
for style in ("atom", "simplified"):
    log = open(f"{sys.argv[1]}/{style}/plasmashell.log", errors="replace").read()
    part = lambda name: next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(name + " ")), "")
    def found(name):
        said = re.findall(r'ATOM found "[^\n]*?" (\d+) (\[.*\])', part(name))
        return json.loads(said[-1][1]) if said else []
    rows = found("hello")
    check(rows and rows[-1] == "Web: Search the web" and sum(r.startswith("Web: ") for r in rows) == 1, f"{style}: the web once, last", rows)
    rows = found("keyword")
    check(sum(r.startswith("Web: ") for r in rows) == 2, f"{style}: a keyword's own row beside it", rows)
    check(found("nothing") == ["Web: Search the web"], f"{style}: nothing found leaves only the web", found("nothing"))
    check('ATOM search asks "firefox and more"' in part("pasted") or 'found "firefox and more"' in part("pasted"), f"{style}: what's copied can be searched for", part("pasted")[-300:])
    check(found("place")[:1] == ["Atom: Clipboard"], f"{style}: the clipboard is the first match", found("place"))
    check("ATOM found open atom/clipboard" in part("place") and re.search(r"ATOM sheet at clipboard", part("place")), f"{style}: and it opens")
    stage = re.compile(r"ATOM (?:atom )?stage \S+ phase (\w+)")
    check(found("look")[:1] == ["Customize: Wallpaper"], f"{style}: the places of the Customize page are found", found("look"))
    # (the launcher that opens after that is the page's own picture of it, on its layer)
    seen = stage.findall(part("look").split('ATOM shell kind "customize"')[-1])
    check('ATOM customize at ["wall"]' in part("look") and seen[:2] == ["closing", "closed"], f"{style}: and it opens there, over the desktop", seen)
    check('ATOM shell kind ""' in part("lookesc"), f"{style}: Esc, Esc: the desktop", part("lookesc")[-300:])
    seen = stage.findall(part("manager"))
    check(seen[-1:] == ["closed"], f"{style}: Esc leaves Atom Manager to the desktop", seen)
    check(found("inside")[:1] == ["Atom: Clipboard"], f"{style}: Atom's places are in the launcher's own search too", found("inside"))
    if style == "atom":
        said = re.findall(r'ATOM names "(.*?)" of (.*)', part("inside"))
        check(said and said[-1][0] == "Clipboard" and said[-1][1].startswith("+1 "), "atom: its neighbours have their names, none before the first", said[-1:])
        said = re.findall(r'ATOM names "(.*?)" of (.*)', part("names"))
        check(said and said[-1][1].startswith("-1 Clipboard at "), "atom: a turn moves the list", said[-1:])
        check("ATOM found open atom/clipboard" in part("nameclick"), "atom: a click on a name opens it")
    cats = json.loads((re.findall(r"ATOM launcher categories (\[.*\])", log) or ["[]"])[-1])
    check(len(cats) > 5 and sum(c.split()[1] == "folder" for c in cats) <= 1, f"{style}: every category has its icon", cats)
    print("     " + ", ".join(cats))
    errors = [x for x in re.findall(r"^.*(?:TypeError|ReferenceError|Unable to assign).*$", log, re.M) if "launcher" in x]
    check(not errors, f"{style}: no errors in the launcher", errors[:4])
sys.exit(fail)
PY
rc=$?
echo "logs and shots: $out"
exit $rc
