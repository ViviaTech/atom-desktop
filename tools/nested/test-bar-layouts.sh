#!/bin/bash
# The taskbar's arrangements (atom/bar.py arrangements(): Atom's, Centred, Quiet) in a nested Plasma: one after the other, undone and
# redone. Widgets an arrangement leaves out wait in the bar's stash and come back with the next one, never as a second one beside it.
# (Picked on the page: test-customize.sh.)
#   tools/nested/test-bar-layouts.sh [OUT_DIR]      (copies the log and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
export ATOM_NESTED_LOCK=1        # (the way back is the test's own: nothing real is written)
pal="$HOME/.local/state/rice/palette-Virtual-0.json"
[ -e "$pal" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
cp "$main" "$t/pal-base.json"
cp "$main" "$pal"
trap 'rm -f "$pal"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
applet() { printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' "$1" "$2"; }
{
printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n\n'
applet 2 com.viviatech.launcher
applet 3 com.viviatech.glimpse
applet 4 com.viviatech.sysstats
applet 5 com.viviatech.status
applet 6 com.viviatech.session
applet 7 com.viviatech.clock
applet 8 com.atom.test.islanda
cat <<L
[Containments][1][Applets][3][Configuration][General]
launchers=applications:org.kde.konsole.desktop,applications:org.kde.dolphin.desktop

[Containments][1][General]
AppletOrder=2;3;4;5;6;7;8
Layout={"version":1,"zones":{"start":[{"id":"launcher","items":[2],"props":{"role":"jewel"}},{"id":"pins","items":[3],"props":{}}],"center":[],"end":[{"id":"meters","items":[4],"props":{}},{"id":"status","items":[5,6],"props":{}},{"id":"clock","items":[7],"props":{}},{"id":"probe","items":[8],"props":{}}]},"stash":[]}

[Containments][20]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image

[Containments][20][Wallpaper][org.kde.image][General]
Image=file://$wall
L
} > "$t/appletsrc"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=52\n' > "$N/config/plasmashellrc"
cp "$T/pal-base.json" "$PAL"
start_plasma 12
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript 'locked = false' >/dev/null
say() { echo "$1 $(python3 "$REPO/rice.py" bar layout --bar 1 | python3 -c 'import json, sys; print(json.dumps(json.load(sys.stdin)))')" >> "$N/out/app.log"; }
R() { python3 "$REPO/rice.py" "$@" >> "$N/out/app.log" 2>&1; sleep 2; }
sleep 1; say first
R bar layout --bar 1 centred; say centred; shot centred
R bar layout --bar 1 quiet; say quiet; shot quiet
R undo; say undo
R redo; say redo
R bar layout atom; say atom; shot atom
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(PAL="$pal" T="$t" ATOM_NESTED_W=2560 ATOM_NESTED_H=1440 ATOM_NESTED_SCALE=1.15 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 180 | tail -1)
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
python3 - "$N/out/app.log" <<'P'
import json, sys
seen = {}
for line in open(sys.argv[1]):
    name, _, body = line.partition(" ")
    if body.startswith('{"version"'):
        seen[name] = json.loads(body)
short = lambda w: w.replace("com.viviatech.", "")
def where(name):
    d = seen.get(name) or {"zones": {}, "stash": []}
    return {z: [[short(w) for w in i["widgets"]] for i in isl] for z, isl in d["zones"].items()}, sorted(short(w) for w in d["stash"])
bad = 0
def ok(what, good, got):
    global bad
    bad += not good
    print("ok  " if good else "FAIL", what, "" if good else got)
centred, quiet, atom = where("centred"), where("quiet"), where("atom")
ok("Centred puts the pins in the middle", centred[0].get("center") == [["glimpse"]], centred)
ok("a widget it leaves out waits in the stash", centred[1] == ["com.atom.test.islanda"], centred)
ok("Quiet is quick settings and the clock, no meters", quiet[0].get("end") == [["quick", "tiling", "session"], ["clock"]], quiet)
ok("the meters wait too", {"sysstats", "status"} <= set(quiet[1]), quiet)
ok("undo is the one before", where("undo")[0] == centred[0], where("undo"))
ok("redo is Quiet again", where("redo")[0] == quiet[0], where("redo"))
ok("Atom's", atom[0].get("end", [[]])[0][-1] == "sysstats" and atom[0].get("start") == [["launcher"], ["glimpse"]], atom)
ok("the waiting widgets came back, no doubles", atom[1] == ["com.atom.test.islanda", "quick"], atom)
sys.exit(1 if bad else 0)
P
code=$?
echo "shots and log: $N/out"
exit $code
