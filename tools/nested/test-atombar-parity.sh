#!/bin/bash
# Atom Bar parity (docs/taskbar/LEDGER.md P1.9): today's bar twice in one nested Plasma with two screens at the main
# screen's size and scale (2560x1440 @1.15 each), on its wallpaper and palette: on the left screen KDE's panel with
# Panel Colorizer and the rice's looks (panel.TEMPLATE, as tools/nested/test-bar.sh builds it), on the right the
# same widgets on Atom's container (plasmoids/com.viviatech.bar) in the islands style. Each bar reports where its
# widgets sit (the left through the test probe in its stretch: "ATOM panel ID {...}", the right through its own
# report: "ATOM bar ID {...}"); the checks compare them, free and docked under a maximized window, within 1 px.
# Shots in $N/out: parity-free.png and parity-docked.png (KDE's bar above Atom's, cropped from both screens),
# full screens free.png / docked.png. ATOM_PARITY_PALETTE=FILE: another palette (a light one, say).
#   tools/nested/test-atombar-parity.sh [OUT_DIR]      (copies the shots and the log there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
repo=$(cd "$here/../.." && pwd)
state="$HOME/.local/state/rice"
pals="$state/palette-Virtual-0.json $state/palette-Virtual-1.json"
for p in $pals; do [ -e "$p" ] && { echo "$p is already there: not touching it" >&2; exit 2; }; done
src=${ATOM_PARITY_PALETTE:-$("$here/main-palette.sh")} || exit 2
t=$(mktemp -d)
# (the inner script copies it in again before Plasma starts: the live displayd may tidy palettes of screens it
# doesn't have away mid-run)
python3 -c "
import json, sys; sys.path.insert(0, sys.argv[1])
from atom import bar
p = json.load(open(sys.argv[2])); p['_bar'] = bar.colors(p)
json.dump(p, open(sys.argv[3] + '/pal.json', 'w'))" "$repo" "$src" "$t"
for p in $pals; do cp "$t/pal.json" "$p"; done
trap 'rm -f $pals' EXIT
wall=$(python3 -c "import json; print(json.load(open('$t/pal.json'))['_wallpaper'])")
pins="preferred://filemanager,applications:org.kde.konsole.desktop,applications:zen.desktop,applications:discord.desktop,applications:steam.desktop,applications:com.microsoft.VSCode.desktop"
source "$here/bar-applets.sh"
# the left screen: KDE's panel (containment 1, widgets 22..) + its desktop (50)
bar_applets 0 1 50 "$wall" "$pins" com.atom.test.probe > "$t/appletsrc"
# the right screen: Atom's container (3, widgets 62..) with the same islands + its desktop (51)
meters=$(python3 -c "import sys; sys.path.insert(0, sys.argv[1]); from atom import panel; print(' '.join(panel.meter_plasmoids(None, include_disabled=True)))" "$repo")
{
    printf '[Containments][3]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=1\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n\n'
    n=62; order=""; m=""
    for p in com.viviatech.launcher com.viviatech.glimpse com.viviatech.shell $meters com.viviatech.sysstats \
             com.viviatech.status com.viviatech.tiling com.viviatech.session com.viviatech.clock; do
        printf '[Containments][3][Applets][%s]\nimmutability=1\nplugin=%s\n\n' $n $p
        [ $p = com.viviatech.glimpse ] && printf '[Containments][3][Applets][%s][Configuration][General]\nlaunchers=%s\n\n' $n "$pins"
        case $p in
            com.viviatech.launcher) L=$n ;; com.viviatech.glimpse) G=$n ;; com.viviatech.shell) S=$n ;;
            com.viviatech.sysstats) m="$m${m:+,}$n" ;; com.viviatech.status) ST=$n ;; com.viviatech.tiling) TI=$n ;;
            com.viviatech.session) SE=$n ;; com.viviatech.clock) C=$n ;; *) m="$m${m:+,}$n" ;;
        esac
        order="$order${order:+;}$n"; n=$((n + 1))
    done
    printf '[Containments][3][General]\nAppletOrder=%s\n' "$order"
    printf 'Layout={"version":1,"zones":{"start":[{"id":"launcher","items":[%s],"props":{"role":"jewel"}},{"id":"pins","items":[%s],"props":{}}],"center":[],"end":[{"id":"meters","items":[%s],"props":{}},{"id":"status","items":[%s,%s,%s],"props":{}},{"id":"clock","items":[%s],"props":{}}]},"stash":[%s]}\n\n' \
        $L $G "$m" $ST $TI $SE $C $S
    printf '[Containments][51]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=1\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n\n'
    printf '[Containments][51][Wallpaper][org.kde.image][General]\nImage=file://%s\n\n' "$wall"
} >> "$t/appletsrc"

cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
for p in 1 3; do printf '[PlasmaViews][Panel %s]\nfloating=0\n\n[PlasmaViews][Panel %s][Defaults]\nthickness=52\n\n' $p $p; done > "$N/config/plasmashellrc"
cp "$HOME/.cache/claude-usage.json" "$N/cache/" 2>/dev/null       # (the meters read it from the cache dir)
for p in Virtual-0 Virtual-1; do cp "$PAL" "$HOME/.local/state/rice/palette-$p.json"; done
start_plasma 12
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "desktops().forEach(d => { d.currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General']; d.writeConfig('Image', 'file://$WALL') })" >/dev/null
kw() { python3 -c "import sys; sys.path.insert(0, sys.argv[2]); from atom import kwinscript; print(kwinscript.run(sys.argv[1], answer=True))" "$1" "$REPO"; }
# KDE's panel gets the rice's settings and both Colorizer looks, as rice.py gives them (Atom's bar is skipped)
python3 "$REPO/tools/nested/bar_looks.py" "$REPO" 260 "$PAL" >> "$N/out/app.log" 2>&1
sleep 5
kw 'answer("screens " + JSON.stringify(workspace.screens.map(s => [s.name, s.geometry.x, s.geometry.y, s.geometry.width, s.geometry.height])))' >> "$N/out/app.log"
mark "free"; sleep 2; shot free
mark "maximize"
# a maximized window on each screen: both bars dock
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & a1=$!
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & a2=$!
sleep 2
kw 'const ws = workspace.windowList().filter(w => w.caption === "user app"); workspace.sendClientToScreen(ws[0], workspace.screens[0]); workspace.sendClientToScreen(ws[1], workspace.screens[1]); ws.forEach(w => w.setMaximize(true, true)); answer("maximized " + ws.map(w => w.output.name).join(","))' >> "$N/out/app.log"
sleep 3
mark "docked"; sleep 2; shot docked
mark "undock"
kill $a1 $a2
sleep 2
mark "end"
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(WALL="$wall" PAL="$t/pal.json" ATOM_NESTED_OUTPUTS=2 ATOM_NESTED_W=2560 ATOM_NESTED_H=1440 ATOM_NESTED_SCALE=1.15 \
    "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 120 | tail -1)
L="$N/out/plasmashell.log"
python3 - "$N" <<'PY'
import json, os, re, sys
N = sys.argv[1]
log = open(f"{N}/out/plasmashell.log", errors="replace").read()
app = open(f"{N}/out/app.log", errors="replace").read() if os.path.exists(f"{N}/out/app.log") else ""
def phase(name):
    return next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(name)), "")
def last(text, kind, cid):
    found = [json.loads(x) for x in re.findall(r"ATOM %s %s (\{.*\})" % (kind, cid), text)]
    return found[-1] if found else None
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)) if info and not ok else ""))
    fail |= not ok
SKIP = {"org.kde.plasma.panelspacer", "luisbocanegra.panel.colorizer", "com.atom.test.probe", "com.viviatech.shell"}
# What differs on purpose (docs/taskbar/LEDGER.md P1.9):
# - KDE's bar runs its row of widgets 2 px past both ends of the screen (atom/panel.py BAR_PAD: -2 left and right, to
#   push Colorizer's plain border's sides off the window), so its corner islands lose 2 px off-screen and every
#   other island sits 2 px nearer the edge it's on. Atom's corner islands are whole: KDE's x is compared shifted back.
# - KDE's widgets are the whole bar's thickness, pushed down by the top padding (6 px under the screen's edge):
#   compared where they show, inside the bar's window.
# - Glimpse sizes its pins off the island's resting height: 46 on an Atom bar, 48 on KDE's (it counts the 2 px
#   BAR_PAD puts under the screen's edge), so each pin may be 1 px smaller.
SHIFT = 2
NARROWER = {"com.viviatech.glimpse": 6}        # px a widget may be narrower on an Atom bar (one a pin)
def kde_items(p):
    wx, wy, ww, wh = p["window"]
    out = {}
    for _, plug, x, y, w, h in p["items"]:
        if plug in SKIP or w <= 0.5:
            continue
        x += SHIFT if x + w / 2 < wx + ww / 2 else -SHIFT
        y0, y1 = max(y, wy), min(y + h, wy + wh)
        out[plug] = [x, y0, w, y1 - y0]
    return out
def atom_items(b):
    ox, oy = b["origin"]
    return {x[1]: [ox + x[2], oy + x[3], x[4], x[5]] for i in b["islands"] for x in i["items"] if x[4] > 0.5}
def off_by(plug, d):
    dx, dy, dw, dh = d
    return max(abs(dx), abs(dy), abs(dh), 0 if -NARROWER.get(plug, 0) <= dw <= 0 else abs(dw)) > 1
shots = {}
for name in ("free", "docked"):
    text = phase(name)
    # (a report before the phase's mark still holds when nothing moved since)
    k = last(text, "panel", 1) or last(log.split("ATOM ## " + name)[0], "panel", 1)
    b = last(text, "bar", 3) or last(log.split("ATOM ## " + name)[0], "bar", 3)
    check(f"{name}: both bars reported", k is not None and b is not None, (k, b))
    if not (k and b):
        continue
    if name == "docked":
        check("docked: Atom's bar docked", b["docked"], b)
        presets = re.findall(r"Reading preset: [^ \n]*", log.split("ATOM ## undock")[0])
        check("docked: Colorizer read its docked look", bool(presets) and presets[-1].endswith("docked"), presets[-3:])
    ki, ai = kde_items(k), atom_items(b)
    check(f"{name}: the same widgets show", sorted(ki) == sorted(ai), (sorted(ki), sorted(ai)))
    rows = []
    for plug in sorted(set(ki) & set(ai), key=lambda p: ki[p][0]):
        d = [round(a - c, 2) for a, c in zip(ai[plug], ki[plug])]
        rows.append((plug.split(".")[-1], ki[plug], ai[plug], d))
    off = [r for r in rows if off_by("com.viviatech." + r[0], r[3]) and off_by(r[0], r[3])]
    print(f"     {name}: widget  KDE [x y w h] (shown, shifted back)  Atom [x y w h]  Atom - KDE")
    for r in rows:
        print(f"       {'*' if r in off else ' '} {r[0]:<12} {r[1]}  {r[2]}  {r[3]}")
    check(f"{name}: every widget within 1 px of KDE's bar", not off, [r[0] for r in off])
    shots[name] = (k, b)
# one above the other: each bar cropped from its screen, KDE's above Atom's
try:
    from PIL import Image
    scr = json.loads(re.search(r"screens (\[.*\])", app).group(1))
    span = max(x[1] + x[3] for x in scr)
    for name, (k, b) in shots.items():
        f = f"{N}/out/{name}.png"
        if not os.path.exists(f):
            continue
        im = Image.open(f)
        s = im.width / span                    # image px per logical px
        crops = []
        for _, x, y, w, h in scr[:2]:
            crops.append(im.crop((round(x * s), round((y + h - 76) * s), round((x + w) * s), round((y + h) * s))))
        out = Image.new("RGB", (max(c.width for c in crops), sum(c.height for c in crops) + 8), (0, 0, 0))
        out.paste(crops[0], (0, 0))
        out.paste(crops[1], (0, crops[0].height + 8))
        out.save(f"{N}/out/parity-{name}.png")
        print(f"     shot: {N}/out/parity-{name}.png")
except Exception as e:                         # (the shots are for people; the numbers above are the test)
    print("     no side-by-side shot:", e)
errs = [l for l in log.splitlines() if re.search(r"(AtomBar|com\.viviatech\.bar|Rice/Bar).*(Error|error|TypeError|ReferenceError)", l)]
check("no QML errors from the Atom bar", not errs, errs[:5])
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/*.png "$L" "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
exit $rc
