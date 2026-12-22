#!/bin/bash
# The bar styles (qml/AtomBar/styles/) in a nested Plasma at the main screen's size, scale, wallpaper and palette: one
# bar worn in every built-in style, picked by `rice.py bar style NAME`, free and with a maximized window. Each loads, keeps
# every widget on the bar, brings its window settings and takes them away again (atom/bar.py style_window()); the drawer is
# as long as its widgets, leaves when the window is maximized and comes back once it's gone. (That it comes back for a
# pointer at the edge too is KWin's: its screen edges don't answer the fake pointer, not for KDE's own panel either.)
#   tools/nested/test-bar-styles.sh [OUT_DIR]      (copies the log and shots there too; ATOM_BAR_MATERIAL=liquid... to look
#   at one material)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
repo=$(cd "$here/../.." && pwd)
pal="$HOME/.local/state/rice/palette-Virtual-0.json"
[ -e "$pal" ] && { echo "a palette-Virtual-0.json is already there: not touching it" >&2; exit 2; }
main=$("$here/main-palette.sh") || exit 2
t=$(mktemp -d)
python3 -c "
import json, os, sys; sys.path.insert(0, sys.argv[1])
from atom import bar
p = json.load(open(sys.argv[2])); p['_bar'] = bar.colors(p)
if os.environ.get('ATOM_BAR_MATERIAL'):
    p.setdefault('_materials', {})['taskbar'] = os.environ['ATOM_BAR_MATERIAL']
json.dump(p, open(sys.argv[3] + '/pal-base.json', 'w'))" "$repo" "$main" "$t"
cp "$t/pal-base.json" "$pal"
trap 'rm -f "$pal"; rm -rf "$t"' EXIT
wall=$(python3 -c "import json; print(json.load(open('$main'))['_wallpaper'])")
python3 - "$t/appletsrc" "$wall" <<'PY'
import json, sys
widgets = {2: "com.viviatech.launcher", 3: "com.viviatech.glimpse", 4: "com.atom.test.islanda", 5: "com.viviatech.claudeusage",
           6: "com.viviatech.sysstats", 7: "com.viviatech.status", 8: "com.viviatech.tiling", 9: "com.viviatech.session",
           10: "com.viviatech.clock"}
isl = lambda i, items, **p: {"id": i, "items": items, "props": p}
layout = {"version": 1, "zones": {"start": [isl("launcher", [2], role="jewel"), isl("pins", [3])], "center": [],
          "end": [isl("test", [4]), isl("meters", [5, 6]), isl("status", [7, 8, 9]), isl("clocks", [10])]}, "stash": []}
out = ["[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n"]
for i, p in widgets.items():
    out.append(f"[Containments][1][Applets][{i}]\nimmutability=1\nplugin={p}\n")
out.append("[Containments][1][Applets][3][Configuration][General]\nlaunchers=preferred://filemanager,applications:org.kde.konsole.desktop,"
           "applications:zen.desktop,applications:steam.desktop\n")
out.append(f"[Containments][1][General]\nAppletOrder={';'.join(map(str, widgets))}\nLayout={json.dumps(layout, separators=(',', ':'))}\n")
out.append("[Containments][10]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=0\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n")
out.append(f"[Containments][10][Wallpaper][org.kde.image][General]\nImage=file://{sys.argv[2]}\n")
open(sys.argv[1], "w").write("\n".join(out))
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=52\n' > "$N/config/plasmashellrc"
cp "$T/pal-base.json" "$PAL"
start_plasma 12
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }
js "desktops().forEach(d => { d.currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General']; d.writeConfig('Image', 'file://$WALL') })" >/dev/null
kw() { python3 -B -c "import sys; sys.path.insert(0, sys.argv[2]); from atom import kwinscript; print(kwinscript.run(sys.argv[1], answer=True))" "$1" "$REPO"; }
where() { echo "where $1 $(kw 'answer(JSON.stringify(workspace.windowList().filter(w => w.dock && String(w.resourceClass).includes("plasmashell") && w.height < 90 && w.height > 30 && w.width > 300 && w.y > 600).map(w => [Math.round(w.x), Math.round(w.y), Math.round(w.width), Math.round(w.height), w.hidden, w.opacity])))')" >> "$N/out/app.log"; }
max() { kw "const w = workspace.windowList().find(w => w.caption === 'user app'); w.setMaximize($1, $1); answer(1)" > /dev/null; }
sleep 3; python3 -B "$REPO/rice.py" bar style full >> "$N/out/app.log" 2>&1; sleep 2      # (so the first one's a change too)
for s in islands bubbles full drawer; do
    cp "$T/pal-base.json" "$PAL"
    mark "$s"; python3 -B "$REPO/rice.py" bar style "$s" >> "$N/out/app.log" 2>&1; sleep 3
    $F move 900 500 wait 200 move 901 501 wait 300; shot "$s"; where "$s"
    qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
    sleep 2; mark "$s maximized"; max true; sleep 2.5; shot "$s-max"; where "$s-max"
    kill $app; sleep 2.5; where "$s-after"
done
# the pointer on the launcher (after the rest: nested, the pointer never leaves a bar it was on, and Plasma keeps that one)
for s in islands bubbles full drawer; do
    python3 -B "$REPO/rice.py" bar style "$s" >> "$N/out/app.log" 2>&1; sleep 2.5
    x=$(python3 -c "
import json, re; r = [json.loads(x) for x in re.findall(r'ATOM bar 1 (\{.*\})', open('$L').read())][-1]
print(r['origin'][0] + 24)")
    mark "$s hover"; $F move $x 1220 wait 200 move $((x + 1)) 1221 wait 900; shot "$s-hover"; $F move 900 500 wait 300
done
mark "options"; python3 -B "$REPO/rice.py" bar style islands >> "$N/out/app.log" 2>&1
js 'var p = panelById(1); p.currentConfigGroup = ["General"]; p.writeConfig("StyleOptions", JSON.stringify({corner: "round", gap: "wide"})); p.reloadConfig()' > /dev/null
sleep 3; $F move 900 500 wait 200 move 901 501 wait 300; shot options; where options
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(WALL="$wall" PAL="$pal" T="$t" ATOM_NESTED_W=2560 ATOM_NESTED_H=1440 ATOM_NESTED_SCALE=1.15 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 200 | tail -1)
python3 - "$N" <<'PY'
import json, re, sys
N = sys.argv[1]
log = open(f"{N}/out/plasmashell.log", errors="replace").read()
app = open(f"{N}/out/app.log", errors="replace").read()
def bars(ph):
    part = next((x for x in re.split(r"qml: ATOM ## ", log) if re.match(re.escape(ph) + r" \d+\n", x)), "")
    return [json.loads(x) for x in re.findall(r"ATOM bar 1 (\{.*\})", part)]
def bar(ph):
    r = bars(ph)
    return r[-1] if r else {}
def docked(s):          # free, then at any moment while its window is maximized (the window goes in the same phase)
    return (seen[s].get("docked"), any([seen[s].get("docked")] + [r["docked"] for r in bars(f"{s} maximized")]))
where = {m[0]: json.loads(m[1]) for m in re.findall(r"where (\S+) (\[.*\])", app)}
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)) if info and not ok else ""))
    fail |= not ok
seen = {}
for s in ("islands", "bubbles", "full", "drawer"):
    b = seen[s] = bar(s)
    on = [i["id"] for i in b.get("islands", []) if i["len"] > 0]
    check(f"{s}: it loads, every island shows", b.get("style") == s and len(on) == 6, (b.get("style"), on))
    inside = all(x[2] >= -1 and x[2] + x[4] <= b["length"] + 1 for i in b.get("islands", []) for x in i["items"])
    check(f"{s}: its widgets are on the bar", bool(b) and inside, b.get("islands"))
check("islands and bubbles dock under a maximized window, full always is, the drawer never",
      [docked(s) for s in seen] == [(False, True), (False, True), (True, True), (False, False)], [docked(s) for s in seen])
p = {s: seen[s].get("panel") or {} for s in seen}
check("the window settings come with a style and go with it", p["full"].get("opacity") == "opaque" and p["drawer"].get("opacity") == "adaptive"
      and p["drawer"].get("hiding") == "dodgewindows" and p["drawer"].get("lengthMode") == "fit"
      and (bar("options").get("panel") or {}).get("hiding") == "none", (p["full"], p["drawer"], bar("options").get("panel")))
d = where.get("drawer") or [[0, 0, 0, 0]]
check("the drawer is as long as its widgets, in the middle", 0 < seen["drawer"].get("length", 0) < 1400
      and abs(d[0][0] + d[0][2] / 2 - 1113) <= 2, (seen["drawer"].get("length"), d))
gone = lambda w: not w or w[0][4] or w[0][1] >= 1250 or w[0][5] == 0
check("it leaves for a maximized window", gone(where.get("drawer-max")), where.get("drawer-max"))
check("and comes back once the window is gone", not gone(where.get("drawer-after")), where.get("drawer-after"))
gaps = lambda b: [q["pos"] - o["pos"] - o["len"] for o, q in zip(b["islands"][2:], b["islands"][3:])] if b.get("islands") else []
check("the options: a wider gap between islands", bool(gaps(seen["islands"])) and all(abs(g - 16) <= 1 for g in gaps(seen["islands"]))
      and all(abs(g - 30) <= 1 for g in gaps(bar("options"))), (gaps(seen["islands"]), gaps(bar("options"))))
errs = [l for l in log.splitlines() if ("AtomBar" in l or "com.viviatech.launcher" in l) and re.search(r"[eE]rror|Cannot|is not a function|Unable", l)]
check("no QML errors from the styles or the launcher", not errs, "\n".join(errs[:10]))
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
exit $rc
