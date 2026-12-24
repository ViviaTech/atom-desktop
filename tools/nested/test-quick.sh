#!/bin/bash
# The light control center (plasmoids/com.viviatech.quick, qml/Atom/panels/Control.qml kind "quick") in a nested Plasma:
# a bar with Quick settings on it, opened by a click, walked with the keys, grown into the whole control center by "All
# controls" and closed from its own island; the wheel over it is the volume. Nothing applies (Shell.debug: volumes,
# brightness and switches are only logged). Then, in a session of its own, Plasma's "Show Alternatives" swaps the
# status island for it: same place, same island.
#   tools/nested/test-quick.sh [OUT_DIR]      (copies the logs and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
pal="$HOME/.local/state/rice/palette-Virtual-0.json"
[ -e "$pal" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
cp "$main" "$t/pal-base.json"
cp "$main" "$pal"
trap 'rm -f "$pal"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
applet() { printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' "$1" "$2"; }
layout() {      # layout SYSTEM PROBE: the bar with SYSTEM as its system widget, and the test's probe if any
    printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n\n'
    applet 2 com.viviatech.launcher
    [ -n "$2" ] && applet 3 "$2"
    applet 4 com.viviatech.sysstats
    applet 5 "$1"
    applet 6 com.viviatech.session
    applet 7 com.viviatech.clock
    cat <<L
[Containments][1][General]
AppletOrder=2;${2:+3;}4;5;6;7
Layout={"version":1,"zones":{"start":[{"id":"launcher","items":[2],"props":{"role":"jewel"}}],"center":[${2:+{\"id\":\"probe\",\"items\":[3],\"props\":{\}\}}],"end":[{"id":"meters","items":[4],"props":{}},{"id":"status","items":[5,6],"props":{}},{"id":"clock","items":[7],"props":{}}]},"stash":[]}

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
}
layout com.viviatech.quick com.atom.test.islanda > "$t/quick"
layout com.viviatech.status "" > "$t/status"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=52\n' > "$N/config/plasmashellrc"
cp "$T/pal-base.json" "$PAL"
python3 "$REPO/tools/nested/fake-services.py" --lag 150 --display "display0:Built-in Screen:1:80" --display "display1:Mi TV:0:100" > "$N/out/fake.log" 2>&1 & fake=$!
sleep 1
start_plasma 10
if [ "$T_WHAT" = quick ]; then
    for i in $(seq 40); do grep -q 'ATOM island quick at' "$L" && break; sleep 0.3; done
    Q=$(grep -o 'ATOM island quick at [0-9]* [0-9]*' "$L" | tail -1 | cut -d' ' -f5,6)
    sleep 1.5
    mark "wheel"; $F move $Q wait 400 wheel -15 wait 200 wheel -15 wait 500
    mark "open"; $F move $Q click wait 1800; shot light
    mark "keys"; $F key 108 wait 500; for k in 108 108 106 106 108; do $F key $k wait 350; done; shot light-keys
    mark "all"; $F key 28 wait 1800; shot whole
    mark "closed"; $F move $Q wait 300 click wait 1200
    mark "again"; $F move $Q click wait 1500
    mark "esc"; $F key 1 wait 900
else
    sleep 2
    qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript 'locked = false' >/dev/null; sleep 1
    python3 "$REPO/rice.py" bar edit >> "$N/out/app.log" 2>&1; sleep 2.5
    # (the keys: along the bar to the status widget, its options, and down to Alternatives)
    for k in 106 106 127; do $F key $k wait 450; done; shot options
    $F key 108 wait 400 key 28 wait 2500; shot alternatives
    say() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript 'var p = panelById(1); p.currentConfigGroup = ["General"]; print(JSON.stringify({widgets: p.widgets().map(w => [w.id, w.type]), layout: JSON.parse(p.readConfig("Layout"))}))'; }
    { echo -n "before "; say; } >> "$N/out/app.log"
    $F move 1964 1156 wait 300 move 1966 1159 wait 300 click wait 2500; shot swapped
    { echo -n "after "; say; } >> "$N/out/app.log"
fi
kill $fake; stop_plasma
I
chmod +x "$t/inner.sh"
run() {         # (each run's files kept apart: the next one starts from an empty folder)
    local n
    n=$(PAL="$pal" T="$t" T_WHAT=$1 ATOM_NESTED_ID=$1 ATOM_NESTED_W=2560 ATOM_NESTED_H=1440 ATOM_NESTED_SCALE=1.15 "$here/run.sh" --plasma "$t/$1" "$t/inner.sh" 120 | tail -1)
    mkdir -p "$out/$1" && cp "$n"/out/* "$out/$1/"
}
out=${copy_to:-$t/out}
run quick & sleep 1
run status & wait          # (side by side)
python3 - "$out" "$(pactl get-default-sink 2>/dev/null)" <<'PY'
import json, re, sys
out, sink = sys.argv[1:3]
log = open(f"{out}/quick/plasmashell.log", errors="replace").read()
app = open(f"{out}/status/app.log", errors="replace").read()
def phase(name):
    return next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(name + " ")), "")
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)) if info and not ok else ""))
    fail |= not ok
turns = len(re.findall(r"ATOM quick volume \d+", phase("wheel")))
if sink in ("", "auto_null"):       # (the PC has no sound output now, a TV off for instance: nothing to turn)
    check("the wheel does nothing without a sound output", turns == 0, phase("wheel")[:300])
else:
    check("the wheel is the volume (dry)", turns == 2, phase("wheel")[:300])
check("a click opens the light control center", 'ATOM shell kind "quick"' in phase("open"), phase("open")[:300])
check("no tray, no TV probe, no modules in it", "ATOM control run" not in phase("open"))
keys = re.findall(r'ATOM control focus (\w+) "([^"]*)"', phase("open") + phase("keys"))
check("the keys walk it: Wi-Fi, Bluetooth, a switch, the brightness or the volume, All controls",
      keys[0] == ("tile", "Wi-Fi") and keys[1] == ("tile", "Bluetooth") and any(k[0] == "pillar" for k in keys) and keys[-1][1] == "All controls", keys)
def height(ph, kind):
    m = re.search(rf"ATOM sheet at {kind} \d+ \d+ (\d+) (\d+)", phase(ph))
    return int(m.group(2)) if m else 0
check("Enter grows it into the whole", 'ATOM shell kind "control"' in phase("all") and height("all", "control") > height("open", "quick") > 0,
      (height("open", "quick"), height("all", "control")))
check("its island closes that too", 'ATOM shell kind ""' in phase("closed") and 'kind "quick"' not in phase("closed"), phase("closed")[:300])
check("and opens the light one again", 'ATOM shell kind "quick"' in phase("again"), phase("again")[:300])
check("Esc closes it", 'ATOM shell kind ""' in phase("esc"), phase("esc")[:300])
said = {m[0]: json.loads(m[1]) for m in re.findall(r"^(before|after) (\{.*\})$", app, re.M)}
def status_island(d):
    names = dict(d["widgets"])
    return next(([names.get(x) for x in i["items"]] for i in d["layout"]["zones"]["end"] if i["id"] == "status"), None)
check("Plasma's alternatives swap the status island for it, where it was",
      len(said) == 2 and status_island(said["before"]) == ["com.viviatech.status", "com.viviatech.session"]
      and status_island(said["after"]) == ["com.viviatech.quick", "com.viviatech.session"], said)
errs = [l for w in ("quick", "status") for l in open(f"{out}/{w}/plasmashell.log", errors="replace")
        if re.search(r"SystemIsland|viviatech\.(quick|status)|panels/|AtomBar|qml/Atom/", l) and re.search(r"rror|Cannot|Unable|not a function|[Bb]inding loop", l)]
check("no QML errors", not errs, "".join(errs[:8]))
sys.exit(fail)
PY
rc=$?
echo "logs and shots: $out"
exit $rc
