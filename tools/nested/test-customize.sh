#!/bin/bash
# The Customize page (qml/Atom/customize/), for real: nested Plasmas whose whole home is a throwaway one, side by side.
#   page     it opens over the desktop at the place asked for; a style picked with the keys is worn and Ctrl+Z takes it back; what's typed is
#            found and Enter puts it on the desktop; Esc leaves the desktop as it was, and the page opens again, as often as it's asked for
#   layers   while they're apart: the one under the pointer lights, once, and stays lit; the wheel and the keys go through them one by one
#   screens  two of them: one or every one is changed; a look that comes with Atom, materials kept under a name, a message that comes
#            meanwhile
#   pad      a controller: it chooses, takes back, finds, looks at the desktop, and moves an island of the taskbar
#   taskbar  what's on it, moved with the pointer, taken off, put back and added; its ways to be laid out; a click on it in Plasma's edit mode
#   keys     the same moves with the keys
#   stick    a controller's left stick is the pointer there, in the launcher too, and A clicks after it; the D-pad has the settings (bin/pad.py)
#   rows     what a setting can do: a right click has the way back to Atom's own; a switch of the Control Center is dragged to its place;
#            what KDE keeps itself is there for KDE's programs
#   kde      KDE's own widgets on the desktop: pressed and dragged on from the shelf, moved, set, bigger, dragged off; each taken back, and done again
#   tools/nested/test-customize.sh [OUT_DIR]        (copies the logs and the shots there)      ATOM_NESTED_RUNS="page taskbar": only those
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
export ATOM_NESTED_LOCK=1        # (nothing real is written, and no system bus)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
python3 - "$t" <<'PY'
import json, sys
from pathlib import Path
from PIL import Image, ImageDraw
t = Path(sys.argv[1])
(t / "walls").mkdir()
im = Image.new("RGB", (1600, 900), (24, 34, 70))
ImageDraw.Draw(im).polygon([(0, 900), (0, 800), (900, 760), (1600, 840), (1600, 900)], fill=(14, 18, 34))
im.save(t / "walls/night.png")


def bar(c, screen, start, end):
    """An Atom taskbar: islands of widgets, each widget [its id, its plugin]"""
    def zone(isl):
        return [{"id": i, "items": [a for a, _ in ws], "props": {"role": "jewel"} if i == "go" else {}} for i, ws in isl]
    every = [w for _, ws in start + end for w in ws]
    layout = {"version": 1, "zones": {"start": zone(start), "center": [], "end": zone(end)}, "stash": []}
    return ([f"[Containments][{c}]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen={screen}\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n"]
            + [f"[Containments][{c}][Applets][{a}]\nimmutability=1\nplugin={p}\n" for a, p in every]
            + [f"[Containments][{c}][General]\nAppletOrder={';'.join(str(a) for a, _ in every)}\nLayout={json.dumps(layout, separators=(',', ':'))}\nStyle=islands\n"])


def desk(screen):
    return [f"[Containments][{40 + 10 * screen}]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen={screen}\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n"]


def small(c, screen):
    return bar(c, screen, [("go", [(c + 1, "com.viviatech.launcher")])], [("time", [(c + 2, "com.viviatech.clock")])])


for part in ("page", "layers", "pad", "rows", "stick", "kde"):
    (t / part).write_text("\n".join(small(1, 0) + desk(0)))
(t / "screens").write_text("\n".join(small(1, 0) + small(20, 1) + desk(0) + desk(1)))
for part in ("taskbar", "keys"):
    (t / part).write_text("\n".join(bar(1, 0, [("go", [(2, "com.viviatech.launcher")]), ("pins", [(3, "com.viviatech.glimpse")])],
                                         [("status", [(4, "com.viviatech.status"), (5, "com.viviatech.network")]), ("time", [(6, "org.kde.plasma.digitalclock")])]) + desk(0)))
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/home.sh"
own_home
start_plasma 9
R "$HOME/Pictures/Wallpapers/night.png" --screen all
js "desktops().forEach(d => { const g = screenGeometry(d.screen); if (!d.widgets('com.viviatech.desk').length) d.addWidget('com.viviatech.desk', g.width - 31, g.height - 31, 1, 1) })" >/dev/null
sleep 3
state() {   # what's there: whose bar is held (the page's screen while it's open), the taskbars, the desktop, the materials, the steps back; and a picture
    settled 0.6
    python3 - "$1" "$(qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Peek cover)" "$REPO" >> "$N/out/states" 2>> "$N/out/said.txt" <<'PY'
import json, sys
sys.path.insert(0, sys.argv[3])
from atom import bar, materials, options, screens, undo, util
from atom.desk import kde
ss = screens.screens()


def laid(b):
    d = bar.template_of(b)
    return {z: [[w.rsplit(".", 1)[-1] for w in i["widgets"]] for i in isl] for z, isl in d["zones"].items()} | {"away": sorted(w.rsplit(".", 1)[-1] for w in d["stash"])}


print(json.dumps({"name": sys.argv[1], "pin": (json.loads(sys.argv[2] or "{}") or {}).get("pin", ""),
                  "style": {s["name"]: (bar.looks(ss).get(s["id"]) or {}).get("style") for s in ss}, "on": [laid(b) for b in bar.bars()],
                  "desk": [w["id"] for w in (util.load_json(util.STATE / "desktop-Virtual-0.json") or {}).get("widgets", [])],
                  "kde": {w["plugin"].rsplit(".", 1)[-1]: [w["box"][k] for k in "xywh"] + [w["set"].get("Agenda", {}).get("showWeekNumbers")] for w in kde.there(ss)},
                  "materials": {s["name"]: {p: options.get(p + ".material", s["id"]) for p in ("taskbar", "launcher", "panels", "windows", "keyboard")} for s in ss},
                  "mixes": [m["name"] for m in materials.mixes()], "steps": [s["what"] for s in undo.load()["steps"]],
                  "set": {k: options.get(k) for k in ("motion.speed", "control.order", "windows.side")}}))
PY
    shot "$1"
}
source "$PART"
stop_plasma
I
cat > "$t/part-page" <<'I'
$F move 700 300 wait 1200; state desktop
customize taskbar; sleep 2.6; state open
K 106 106 28; sleep 1.5; state bubbles                 # (the first key only shows where they start: the styles)
undo; state undone
$F type weather wait 1200; shot found; K 28; sleep 2; state weather
for i in 1 2 3; do $F key 1 wait 900; done; sleep 1.5; state left
for i in 1 2; do
    customize "desktop clock"; sleep 2.6; state "again$i"
    for k in 1 2 3; do $F key 1 wait 900; done; sleep 1.5; state "left$i"
done
I
cat > "$t/part-layers" <<'I'
listen
$F move 700 100 wait 600; state start
sweep() { local s="" i; for i in $(seq 0 60); do s="$s move $(($1 + ($3 - $1) * i / 60)) $(($2 + ($4 - $2) * i / 60)) wait 40"; done; $F $s wait 500; }
customize; sleep 2.4; shot layers
mark "over them"; sweep 430 660 900 419; shot lit; mark "back"; sweep 900 419 684 812
mark "wheel"; $F move 680 807 wait 200 move 684 812 wait 400 wheel -15 wait 500 wheel -15 wait 500 move 686 813 wait 200 click wait 1500; mark "opened"; $F key 1 wait 1200
mark "keys"; $F key 103 wait 350 key 103 wait 350 key 103 wait 350 key 103 wait 350 key 108 wait 350 key 108 wait 350; mark "done"
$F key 1 wait 1500; state left
I
cat > "$t/part-screens" <<'I'
listen
$F move 700 300 wait 600; state start
customize taskbar; sleep 2.6; press "Style: Bubbles"; sleep 1; state one
press "All"; press "Style: Full"; sleep 1.5; state all
undo; undo; state undone
customize look; sleep 2; shot looks; press "Northern light"; sleep 1.5; state look
undo; state look.undone
customize "taskbar material"; sleep 2; press "Colour: Tinted dark"; press "Keep as a mix"; sleep 0.6; shot name; $F type "Mine" wait 500 key 28 wait 1500; state mix
notify-send -a "Signal" "Over the page" "A message while the page is open" >/dev/null 2>&1; sleep 1.8; shot card
# on the other screen, straight from this one: its taskbar is in the picture; then the screen goes, and comes back
mark "over there"; post open '{"panel":"customize","screen":"Virtual-1"}'; sleep 2.6; shot there; mark "unplugged"
kscreen-doctor output.Virtual-1.disable >/dev/null 2>&1; sleep 3; kscreen-doctor output.Virtual-1.enable output.Virtual-1.position.1600,0 >/dev/null 2>&1; sleep 4; shot back; mark "plugged in"
I
cat > "$t/part-pad" <<'I'
listen
$F move 700 300 wait 600
exec 3> >(python3 "$REPO/tools/nested/pad.py" - > /dev/null)         # (one controller, plugged in all along)
pad() { echo "gap:300 $*" >&3; sleep "$(python3 -c "print(0.7 + 0.4 * $#)")"; }
sleep 1.5; state start
customize "windows material"; sleep 2; pad down right; pad south; state pad.chosen
pad start; sleep 1.5; state pad.undone                                                      # (≡ takes it back)
pad north; sleep 0.6; shot pad.find; pad east; pad select; sleep 1.2; shot pad.look; pad east     # (Y finds; View: only the desktop, till the next button)
pad east; pad east; pad east; sleep 1; state pad.left
customize taskbar; sleep 2.6; pad down
for i in $(seq 40); do pad rb; [ "$(focus)" = Launcher ] || continue; pad down; [ "$(focus)" = "Launcher, an island" ] && break; done
pad right; pad west; pad left; shot pad.held; pad south; state pad.moved; pad start; sleep 1.5; state pad.back
pad east; pad east
exec 3>&-
I
cat > "$t/part-taskbar" <<'I'
listen
js 'locked = false' >/dev/null
$F move 700 300 wait 600; state start
mark "edit mode"; python3 -c "import dbus; dbus.Interface(dbus.SessionBus().get_object('org.kde.plasmashell', '/PlasmaShell'), 'org.freedesktop.DBus.Properties').Set('org.kde.PlasmaShell', 'editMode', dbus.Boolean(True))"; sleep 2
$F move 700 874 wait 200 move 701 875 wait 300 click wait 2500; state open
echo "edit mode after the click: $(qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.editMode)" >> "$N/out/said.txt"
# with the pointer: a widget onto another island, an island to the middle, a widget off the bar
drag() { $F move $1 $2 wait 300 drag $1 $2 $3 $4 wait 1600; }
speed=$(at "Network speed"); clock=$(at "Digital Clock"); y=${clock#* }
drag $speed $clock; state onto; undo; state onto.undone
drag $clock 800 $y; state middle; undo; state middle.undone
drag $speed ${speed% *} $((y + 190)); state off; undo; state off.undone; redo; state off.redone; undo
press "Network speed"; state sheet
customize taskbar; sleep 1.5
# off the shelf: pressed, it gets an island of its own; dragged, it goes in where it's let go
press "Disk space, Atom"; sleep 1; state added
new=$(at "Clipboard, Button"); clock=$(at "Digital Clock"); drag $new $clock; sleep 1; state dropped; undo; undo; state shelf.undone
# another way to lay it all out, from the row's own choices
$F type "start from" wait 1200; shot found; K 28; sleep 1.5; K 106 28; sleep 2; state way; undo; state way.undone
# one that hides is there to be seen, and the keys stay the page's; as long as it needs: shorter than its edge; from edge to edge
R bar set --bar 1 hiding=autohide; sleep 1; mark "hides"; customize taskbar; sleep 2.6; shot hides; $F key 1 wait 900; mark "its keys"; $F key 1 wait 1500; R bar set --bar 1 hiding=none
mark "whole"; R bar set --bar 1 lengthMode=fit; sleep 2; mark "as needed"; R bar set --bar 1 lengthMode=fill; sleep 1.5; for e in right bottom left top bottom; do R bar set --bar 1 location=$e; sleep 1.4; done; mark "edges"
customize taskbar; sleep 2
for i in 1 2 3; do $F key 1 wait 900; done; sleep 1; state left
I
cat > "$t/part-keys" <<'I'
listen
state start
# Enter held picks it up, the arrows move it, Down is off the bar, Esc puts it back
to() {      # the arrows' focus onto a widget of the bar, from wherever it is: Tab to the bar's own group, whose first is the launcher, and along
    local i
    [ "$(focus)" = "$1" ] && return
    for i in $(seq 40); do      # (the sheet has a row of that name too: the one on the bar has its island's name under it)
        $F key 15 wait 200; [ "$(focus)" = Launcher ] || continue
        $F key 108 wait 200; [ "$(focus)" = "Launcher, an island" ] && break
    done
    $F key 103 wait 200
    for i in $(seq 8); do [ "$(focus)" = "$1" ] && return; $F key 106 wait 200; done
    echo "the keys never got to $1" >> "$N/out/lost"
}
hold() { $F keydown 28 wait 600 keyup 28 wait 400; }
customize taskbar; sleep 2.6; K 106; to "Network speed"; hold; K 105; state held; K 28; state stepped; undo; state stepped.undone
to "Network speed"; hold; K 108; state over; K 1; state let.go
to "Network speed"; hold; K 108 28; state away; undo
I
cat > "$t/part-rows" <<'I'
listen
$F move 700 300 wait 600; state start
customize motion; sleep 2.4; R set motion.speed 1.5; sleep 0.8; state fast
$F move $(at "Speed") wait 300 click right wait 900; shot menu; K 108 28; state calm
customize "panels control"; sleep 2.4
$F move 700 300 wait 300 drag $(at "Do Not Disturb") $(at "Airplane mode") wait 1400; state moved; undo; state moved.undone
customize windows; sleep 2.4; press "Buttons: Left"; state left; cp "$N/config/kwinrc" "$N/out/kwinrc.left"; undo; state left.undone; cp "$N/config/kwinrc" "$N/out/kwinrc.back"
I
cat > "$t/part-kde" <<'I'
listen
$F move 700 300 wait 600; state start
customize desktop; sleep 2.6
there() { local n p; for n in 1 2 3; do p=$(at "$1" $n); [ "${p%% *}" -lt 950 ] && [ "$p" != "2 2" ] && echo "$p" && return; done; echo "$1 isn't in the picture" >> "$N/out/lost"; echo 2 2; }     # (its row on the sheet is called that too)
drag() { $F move $1 $2 wait 300 drag $1 $2 $3 $4 wait 2400; }
press "Analog Clock, KDE"; sleep 2; state pressed; undo; sleep 1; state pressed.undone
drag $(at "Calendar, KDE") 330 330; state dropped
drag $(there "Calendar") 640 300; state moved; undo; sleep 1; state moved.undone; redo; sleep 1; state moved.redone
customize "desktop"; sleep 1.6; press "Calendar" 1; sleep 1; press Bigger; sleep 2; state bigger; undo; sleep 1
R undo --widget "$(python3 "$REPO/rice.py" desk --json | python3 -c 'import json, sys; print(json.load(sys.stdin)["kde"][0]["id"])')" '{"showWeekNumbers": true}' '{"showWeekNumbers": false}' "Calendar"; R undo; sleep 1; state told
customize desktop; sleep 2; drag $(there "Calendar") 640 800; state off; undo; sleep 1.5; state off.undone
I
cat > "$t/part-stick" <<'I'
listen
mkfifo "$N/keys"; exec 6<> "$N/keys"         # (what the daemon would press, for this session alone)
"$F" stream < "$N/keys" > "$N/out/fakein.log" 2>&1 6>&- &
printf 'atom\n' > "$N/config/atom-test-style"
ATOM_PAD_TEST="$N/keys" python3 -B "$REPO/bin/pad.py" run > "$N/out/pad.log" 2>&1 6>&- & daemon=$!
exec 3> >(python3 "$REPO/tools/nested/pad.py" - > /dev/null 6>&-)
pad() { echo "gap:250 $*" >&3; sleep "$(python3 -c "print(0.7 + 0.35 * $#)")"; }
sleep 3
customize "windows material"; sleep 2.2; pad down; pad down; mark "keys on $(focus)"
$F move 700 300 wait 300
mark "push"; pad hold:400 stick-right; mark "let go"; state stick
at "Material: Solid" > "$N/out/solid"; read -r x y < "$N/out/solid"
$F move "$x" "$y" wait 400
pad south; sleep 1.2; state stick.chosen
mark "dpad"; pad hold:60 down; mark "enter"; pad south; sleep 1; state dpad
pad east; pad east; pad east; sleep 1.5
post open '{"panel":"launcher","screen":"Virtual-0"}'; sleep 2
mark "over there"; $F move 700 300 wait 300; pad hold:300 stick-left; mark "done there"; pad east; sleep 1
exec 3>&-; kill $daemon; exec 6>&-
I
chmod +x "$t/inner.sh"
runs=${ATOM_NESTED_RUNS:-page layers screens pad taskbar keys rows stick kde}
for part in $runs; do
    outputs=1; [ "$part" = screens ] && outputs=2
    PART="$t/part-$part" WALLS="$t/walls" ATOM_NESTED_OUTPUTS=$outputs ATOM_NESTED_ID=${ATOM_NESTED_ID:-customize}-$part "$here/run.sh" --plasma "$t/$part" "$t/inner.sh" 170 | tail -1 > "$t/$part.at" &
done
wait
rc=0
for part in $runs; do
N=$(cat "$t/$part.at")
echo "-- $part"
python3 - "$N" "$part" <<'PY' || rc=1
import json, re, sys
from pathlib import Path
import numpy as np
from PIL import Image
N, part = Path(sys.argv[1]) / "out", sys.argv[2]
def text(f): return (N / f).read_text(errors="replace") if (N / f).exists() else ""
log, said = text("plasmashell.log"), text("rice.log")
S = {s["name"]: s for s in map(json.loads, text("states").splitlines())}
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)[:900]) if info != "" and not ok else ""))
    fail |= not ok
def pic(name): return np.asarray(Image.open(N / f"{name}.png").convert("RGB").resize((800, 450)), int)
def other(a, b, rows=slice(None)):              # the share of the picture that isn't the same
    return float((np.abs(pic(a) - pic(b)).sum(axis=2) > 40)[rows].mean())
A, B = "Virtual-0", "Virtual-1"
style = lambda s: [S[s]["style"].get(o) for o in sorted(S[s]["style"])]
if part == "page":
    is_up = lambda s: S[s]["pin"] == A and other("desktop", s) > 0.3
    away = lambda s: S[s]["pin"] == "" and other("desktop", s) < 0.12
    check("it opens over the desktop", is_up("open"), (S["open"]["pin"], other("desktop", "open")))
    check("a style picked with the keys is worn", (style("open"), style("bubbles")) == (["islands"], ["bubbles"]), (style("open"), style("bubbles")))
    check("Ctrl+Z takes it back", style("undone") == ["islands"], style("undone"))
    check("typed, found, Enter: it's on the desktop", "weather" in S["weather"]["desk"] and "weather" not in S["undone"]["desk"], (S["undone"]["desk"], S["weather"]["desk"]))
    check("Esc leaves, and the desktop is back", away("left"), (S["left"]["pin"], other("desktop", "left")))
    check("it opens again, and again", is_up("again1") and is_up("again2"), [(S[s]["pin"], other("desktop", s)) for s in ("again1", "again2")])
    check("...and leaves nothing behind", away("left1") and away("left2") and other("left", "left2") < 0.01, [(S[s]["pin"], other("left", s)) for s in ("left1", "left2")])
differ = lambda a, b: {k: (S[a][k], S[b][k]) for k in S[a] if k not in ("name", "steps", "pin") and S[a][k] != S[b][k]}
if part == "screens":
    check("a style, for this screen", style("one") == ["bubbles", "islands"], style("one"))
    check("All: for every screen", style("all") == ["full", "full"], style("all"))
    check("two steps back: as it was", differ("start", "undone") == {}, differ("start", "undone"))
    m = S["look"]["materials"]
    check("a look that comes with Atom", set(m[A].values()) == {"aurora"}, m)
    check("...is one step", differ("start", "look.undone") == {}, differ("start", "look.undone"))
    check("materials kept under a name", "Mine" in S["mix"]["mixes"], S["mix"]["mixes"])
    card = re.findall(r"ATOM card at card Over the page (\d+) (\d+)", log)
    check("a message that comes meanwhile is seen", bool(card), card)
if part == "pad":
    chosen, was = (S[s]["materials"][A]["windows"] for s in ("pad.chosen", "start"))
    check("a controller chooses", chosen != was, (was, chosen))
    check("...takes it back with its menu button", differ("start", "pad.undone") == {}, differ("start", "pad.undone"))
    pad = log.split("ATOM settings run")[-1]
    check("...finds, and looks at the desktop", "a line to type in true" in pad and "looks at the desktop true" in pad, pad[-300:])
    laid = lambda s: S[s]["on"][0]
    check("...picks an island up and leaves it somewhere else", laid("pad.moved") != laid("start") and "clock" in str(laid("pad.moved")["start"] + laid("pad.moved")["center"]), laid("pad.moved"))
    check("...and back", laid("pad.back") == laid("start"), laid("pad.back"))
    check("...and leaves", S["pad.chosen"]["pin"] == A and S["pad.left"]["pin"] == "", (S["pad.chosen"]["pin"], S["pad.left"]["pin"]))
if part == "taskbar":
    on = lambda s: S[s]["on"][0]
    bar = lambda s: {z: on(s)[z] for z in ("start", "center", "end")}       # (what an undone step had added waits in "away", with its settings)
    edit = log.split("ATOM ## edit mode")[-1]
    check("a click on it in Plasma's edit mode opens it, and that mode ends", 'ATOM customize at ["taskbar"]' in edit and "after the click: false" in text("said.txt"), text("said.txt"))
    check("a widget dragged onto another island", sorted(on("onto")["end"][-1]) == ["digitalclock", "network"] and len(on("onto")["end"]) == 2, on("onto"))
    check("...and back", on("onto.undone") == on("start"), on("onto.undone"))
    check("an island dragged to the middle", on("middle")["center"] == [["digitalclock"]], on("middle"))
    check("...and back", on("middle.undone") == on("start"), on("middle.undone"))
    check("a widget dragged off waits, with its settings", on("off")["away"] == ["network"] and "network" not in str(on("off")["end"]), on("off"))
    check("...back, and off again", on("off.undone") == on("start") and on("off.redone") == on("off"), (on("off.undone"), on("off.redone")))
    check("pressed, its settings are there", 'ATOM customize at ["taskbar","status","5"]' in log, re.findall(r"ATOM customize at .*", log)[-4:])
    check("one off the shelf, pressed: an island of its own", ["storage"] in on("added")["center"], on("added"))
    check("...dragged: where it's let go", any("digitalclock" in i and "button#atom/clipboard" in i for i in on("dropped")["end"]), on("dropped"))
    check("...and back", bar("shelf.undone") == bar("start"), on("shelf.undone"))
    check("another way to lay it out", on("way") != on("start"), on("way"))
    check("...and back", bar("way.undone") == bar("start"), on("way.undone"))
    check("Esc leaves", S["left"]["pin"] == "", S["left"]["pin"])
    told = lambda a, b: log.split(f"ATOM ## {a}")[-1].split(f"ATOM ## {b}")[0]
    docks = [w for w in json.loads((re.findall(r"ATOM customize windows (\[.*\])", log.split("ATOM ## its keys")[0]) or ["[]"])[-1]) if w["dock"] and 30 < w["h"] < 100]          # (what it was told last: the same as before the taskbar hid says nothing new)
    check("one that hides is in the picture", len(docks) == 1, docks)
    check("...and the keys are still the page's", "ATOM customize at [] pose" in told("hides", "its keys"), told("hides", "its keys")[-400:])
    long = [json.loads(x)["length"] for x in re.findall(r"ATOM bar 1 (\{.*\})", told("whole", "as needed"))]
    check("as long as it needs: not its whole edge", long and 100 < long[-1] < 1400, long)
    wrong = re.findall(r".*(?:Grid contains|Incorrect argument|pipeline).*", told("as needed", "edges"))
    check("from edge to edge without an error", not wrong, wrong[:3])
if part == "keys":
    on = lambda s: S[s]["on"][0]
    check("Enter held, an arrow: it's elsewhere on the bar, and nothing is kept yet", on("held") == on("start") and 'ATOM bar 1' in log, on("held"))
    check("Enter again keeps it", on("stepped") != on("start") and "network" in str(on("stepped")["end"]) and on("stepped.undone") == on("start"), (on("stepped"), on("stepped.undone")))
    check("Esc puts it back", on("let.go") == on("start"), on("let.go"))
    check("Down takes it off", on("away")["away"] == ["network"], on("away"))
if part == "rows":
    chose = lambda s, k: S[s]["set"][k]
    check("a right click has the way back to Atom's own", (chose("fast", "motion.speed"), chose("calm", "motion.speed")) == (1.5, 1.0), (chose("fast", "motion.speed"), chose("calm", "motion.speed")))
    order = chose("moved", "control.order")
    check("a switch dragged to its place", "dnd" in order and "airplane" in order and order.index("dnd") > order.index("airplane"), order)
    check("...and back", differ("calm", "moved.undone") == {}, differ("calm", "moved.undone"))
    check("a window's buttons on the left, for KWin", chose("left", "windows.side") == "left" and re.search(r"ButtonsOnLeft=\S*X", text("kwinrc.left")), text("kwinrc.left")[-600:])
    check("...and back", chose("left.undone", "windows.side") == chose("start", "windows.side") and not re.search(r"ButtonsOnLeft=\S*X", text("kwinrc.back")), text("kwinrc.back")[-600:])
if part == "kde":
    on = lambda s: S[s]["kde"]
    place = lambda s: on(s).get("calendar", [])[:2]
    size = lambda s: on(s).get("calendar", [])[2:4]
    check("one off the shelf, pressed: it's on the desktop", list(on("pressed")) == ["analogclock"] and on("pressed")["analogclock"][0] > 700, on("pressed"))
    check("...and back", on("pressed.undone") == {}, on("pressed.undone"))
    check("...dragged: where it's let go", list(on("dropped")) == ["calendar"] and place("dropped")[0] < 700, on("dropped"))
    check("moved in the picture", place("moved") != place("dropped") and place("moved")[0] > place("dropped")[0] + 100 and size("moved") == size("dropped"), (on("dropped"), on("moved")))
    check("...back, and there again", on("moved.undone") == on("dropped") and on("moved.redone") == on("moved"), (on("moved.undone"), on("moved.redone")))
    check("bigger, in its shape, and back", size("bigger")[0] > size("moved")[0] and abs(size("bigger")[0] / size("bigger")[1] - size("moved")[0] / size("moved")[1]) < 0.2 and place("told") == place("moved"), (on("bigger"), on("told")))
    check("what KDE's own page set of it is taken back", on("told")["calendar"][4] in (True, "true"), on("told"))
    check("dragged off", on("off") == {}, on("off"))
    check("...and back as it was, settings and all", on("off.undone") == on("told"), (on("told"), on("off.undone")))
if part == "screens":
    told = lambda a, b: log.split(f"ATOM ## {a}")[-1].split(f"ATOM ## {b}")[0]
    docks = [w for w in json.loads((re.findall(r"ATOM customize windows (\[.*\])", told("over there", "unplugged")) or ["[]"])[-1]) if w["dock"] and w["screen"] == "Virtual-1"]
    check("opened on the other screen: its taskbar is in the picture", bool(docks), told("over there", "unplugged")[-300:])
    after = told("unplugged", "plugged in")
    check("its screen goes, and nothing comes back with it by itself", "customize went with its screen" in after and not re.search(r'ATOM shell kind "\w+', after), re.findall(r"ATOM shell kind.*", after))
if part == "layers":
    ORDER = ["wall", "desktop", "taskbar", "windows", "launcher", "panels", "pointer"]
    lit = lambda a, b: re.findall(r"ATOM customize lights (\w+)", log.split(f"ATOM ## {a}")[-1].split(f"ATOM ## {b}")[0])
    over = lit("over them", "back")
    check("each layer lights as the pointer comes to it, and none goes out under it", over[:len(ORDER)] == ORDER and "nothing" not in over, over)
    check("...and on the way back", "nothing" not in lit("back", "wheel") and lit("back", "wheel")[-1:] == ["wall"], lit("back", "wheel"))
    wheel = lit("wheel", "opened")
    check("the wheel goes through them, and a press opens the one that's lit", wheel[-3:] == ["desktop", "taskbar", "nothing"] and 'ATOM customize at ["taskbar"]' in log.split("ATOM ## wheel")[-1].split("ATOM ## keys")[0], wheel)
    keys = lit("keys", "done")
    check("the keys light one after the other, with nothing in between", "nothing" not in keys and len(keys) >= 5 and all(abs(ORDER.index(a) - ORDER.index(b)) == 1 for a, b in zip(keys, keys[1:])), keys)
if part == "stick":
    step = lambda a, b: log.split(f"ATOM ## {a}")[-1].split(f"ATOM ## {b}")[0]
    first = re.search(r"ATOM ## keys on (.*) \d+", log)
    check("the D-pad goes through the settings", bool(first and first[1].strip()), first and first[0])
    push = step("push", "let go")
    check("the stick is the pointer: the keys let go, and nothing moves on from where they were", "pad pointing true" in push and "customize keys on" not in push and "customize focus" not in push, push[-600:])
    check("...it's seen moving", "ATOM customize points at" in push, push[-600:])
    check("A clicks what's under it", S["stick.chosen"]["materials"][A]["windows"] == "solid" and S["stick"]["materials"][A]["windows"] != "solid", (S["stick"]["materials"][A], S["stick.chosen"]["materials"][A]))
    check("the D-pad has the keys again, and A is Enter", "pad pointing false" in step("dpad", "enter") and "customize keys on" in step("dpad", "enter"), step("dpad", "enter")[-600:])
    check("the launcher's too", "pad pointing true" in step("over there", "done there"), step("over there", "done there")[-600:])
lost = text("lost")
check("everything it pressed was there", not lost, lost)
bad = sorted({x for x in log.splitlines() if re.search(r"(qml/Atom/customize|AtomBar|KdeWidgets).*(Error|Warning|undefined|not a |Unable|loop)|Atom customize:", x)})
check("no errors of the page's in the log", not bad, bad[:5])
wrong = [x for x in said.splitlines() if x.startswith("exit ") and not x.startswith("exit 0")]
check("every command went well", not wrong, wrong)
sys.exit(fail)
PY
[ -n "$copy_to" ] && mkdir -p "$copy_to/$part" && cp -r "$N/out/." "$copy_to/$part/"
rm -rf "${N:?}/home"
done
exit $rc
