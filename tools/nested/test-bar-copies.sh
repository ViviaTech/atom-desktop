#!/bin/bash
# How a bar looks, on other bars and later (atom/bar.py look(), copy(), wear(); presets.wear_bars()), in a nested Plasma
# with two screens, an Atom bar on each: a style and its option on one screen's bar alone; that bar copied to the other
# screen (its islands, style and option; the widget the other had goes to its stash; each keeps its size); the two
# remembered as a saved look does, one put in another style, and the look brought back (Plasma's window settings with it).
# Then the islands on every screen (Bus "cover" `every`, what settings bar.follow off says) and back on the pointer's.
#   tools/nested/test-bar-copies.sh [OUT_DIR]
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
python3 - "$t/appletsrc" <<'PY'
import json, sys
out = []
def bar(c, screen, widgets, islands):
    out.append(f"[Containments][{c}]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen={screen}\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n")
    for i, p in widgets.items():
        out.append(f"[Containments][{c}][Applets][{i}]\nimmutability=1\nplugin={p}\n")
    layout = {"version": 1, "zones": {"start": islands[:1], "center": [], "end": islands[1:]}, "stash": []}
    out.append(f"[Containments][{c}][General]\nAppletOrder={';'.join(map(str, widgets))}\nLayout={json.dumps(layout, separators=(',', ':'))}\nStyle=islands\n")
bar(1, 0, {2: "com.viviatech.launcher", 3: "com.viviatech.clock", 4: "org.kde.plasma.digitalclock", 5: "com.atom.test.probe"},
    [{"id": "go", "items": [2], "props": {"role": "jewel"}}, {"id": "time", "items": [3, 4], "props": {}}, {"id": "probe", "items": [5], "props": {}}])
bar(20, 1, {21: "com.viviatech.launcher", 22: "com.viviatech.sysstats"},
    [{"id": "go", "items": [21], "props": {}}, {"id": "meters", "items": [22], "props": {}}])
for c, s in ((40, 0), (41, 1)):
    out.append(f"[Containments][{c}]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen={s}\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n")
open(sys.argv[1], "w").write("\n".join(out))
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=49\n\n[PlasmaViews][Panel 20]\nfloating=0\n\n[PlasmaViews][Panel 20][Defaults]\nthickness=61\n' > "$N/config/plasmashellrc"
start_plasma 10
cp "$REPO/kwin/rice_islands/contents/ui/main.qml" "$N/islands.qml"
sid=$(qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.loadDeclarativeScript "$N/islands.qml" rice_islands_test)
qdbus6 org.kde.KWin /Scripting/Script$sid org.kde.kwin.Script.run
cat > "$T/py.py" <<'PY'
import json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from atom import bar, kwinscript, presets, screens
T, N = Path(sys.argv[2]), sys.argv[3]
bar.BACKUPS, bar.CONFIG = T / "backups", Path(N) / "config"
SS = [{"screen": i, "id": "D%d" % i, "name": "Virtual-%d" % i, "ui": 1.0, "display": {}} for i in (0, 1)]
screens.screens = lambda *a: SS
what, rest = sys.argv[4], sys.argv[5:]
if what == "state":
    out = {b["id"]: dict(bar.look(b), height=b["height"], template=bar.template_of(b)) for b in bar.bars()}
    print("state " + rest[0] + " " + json.dumps(out))
elif what == "save":
    (T / "looks.json").write_text(json.dumps(bar.looks(SS)))
elif what == "load":
    looks = json.loads((T / "looks.json").read_text())
    now = bar.looks(SS)
    print("matches " + json.dumps([bar.same_look(looks[i], now[i]) for i in ("D0", "D1")]))
    print("worn " + json.dumps(presets.wear_bars({i: {"bar": v} for i, v in looks.items()}, SS)))
elif what == "opacity":
    js = '''const out = {}
for (const w of workspace.windowList())
    if (w.dock && String(w.resourceClass).includes("plasmashell") && w.height < 90 && w.height > 30 && w.width > 300 && w.y > 600)
        out[w.output.name] = Math.round(w.opacity * 100) / 100
answer(JSON.stringify(out))'''
    print("opacity " + rest[0] + " " + str(kwinscript.run(js, answer=True)))
else:
    print("ran " + json.dumps([what] + rest))
    bar.command([what] + rest)
PY
py() { python3 -B "$T/py.py" "$REPO" "$T" "$N" "$@" >> "$N/out/app.log" 2>&1; }
$F move 800 450 wait 200 move 801 451 wait 300
py state start
mark "one screen";  py style --screen Virtual-0 bubbles; py option --screen Virtual-0 corner=soft; sleep 2; py state one
mark "copied";      py copy --screen Virtual-0; sleep 4; py state copied; shot copied
mark "saved";       py save; py style --bar 20 drawer; sleep 3; py state changed
mark "loaded";      py load; sleep 3; py state loaded
mark "follow";      $F move 820 460 wait 700; py opacity follow
mark "every";       qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post cover '{"screens":[],"pin":"","every":true}'
                    $F move 2400 450 wait 900; py opacity every; shot every
mark "covered";     qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post cover '{"screens":["Virtual-0"],"pin":"","every":true}'
                    $F move 820 460 wait 900; py opacity covered
mark "again";       qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post cover '{"screens":[],"pin":"","every":false}'
                    $F move 2400 450 wait 900; py opacity again
mark end
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(T="$t" ATOM_NESTED_OUTPUTS=2 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 150 | tail -1)
python3 - "$N" <<'PY'
import json, re, sys
N = sys.argv[1]
log = open(f"{N}/out/plasmashell.log", errors="replace").read()
app = open(f"{N}/out/app.log", errors="replace").read()
bad = 0
def want(what, ok, got=""):
    global bad
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"   [{got}]"))
    bad |= not ok
state = {k: json.loads(v) for k, v in re.findall(r"^state (\w+) (\{.*\})$", app, re.M)}
op = {k: json.loads(v) for k, v in re.findall(r"^opacity (\w+) (\{.*\})$", app, re.M)}
S = lambda k, b: state.get(k, {}).get(b, {})
widgets = lambda s: [w for z in s.get("template", {}).get("zones", {}).values() for isl in z for w in isl["widgets"]]
want("a style on one screen's bar", (S("one", "1").get("style"), S("one", "20").get("style")) == ("bubbles", "islands"), state.get("one"))
want("...and its option", S("one", "1").get("options") == {"corner": "soft"} and S("one", "20").get("options") == {}, S("one", "1"))
a, b = S("copied", "1"), S("copied", "20")
want("the copy has the same islands", widgets(a) == widgets(b) != [] and [i["id"] for i in b["template"]["zones"]["end"]] == ["time", "probe"], b)
want("...the same style, option and window settings", all(a.get(k) == b.get(k) for k in ("style", "options", "window")), b)
want("...what it had waits in its stash", b.get("template", {}).get("stash") == ["com.viviatech.sysstats"], b.get("template"))
want("...and it keeps its own size", b.get("height") == S("start", "20").get("height") != a.get("height"), (a.get("height"), b.get("height")))
c = S("changed", "20")
want("another style changes the look", c.get("style") == "drawer" and c.get("window", {}).get("hiding") == "dodgewindows", c)
want("...which the saved one tells", "matches [true, false]" in app, re.findall(r"matches.*", app))
want("loading it touches that bar alone", "worn [20]" in app, re.findall(r"worn.*", app))
want("...and brings the style and Plasma's settings back", all(S("loaded", "20").get(k) == b.get(k) for k in ("style", "options", "window")), S("loaded", "20"))
want("...the widgets stay", S("loaded", "20").get("template") == b.get("template"), S("loaded", "20").get("template"))
want("the islands follow the pointer", op.get("follow") == {"Virtual-0": 1, "Virtual-1": 0}, op.get("follow"))
want("...or show on every screen", op.get("every") == {"Virtual-0": 1, "Virtual-1": 1}, op.get("every"))
want("...but a covered one", op.get("covered") == {"Virtual-0": 0, "Virtual-1": 1}, op.get("covered"))
want("...and follow it again", op.get("again") == {"Virtual-0": 0, "Virtual-1": 1}, op.get("again"))
want("the shell knows they're on every screen", '"every":true' in log, "")
errs = sorted({x for x in log.splitlines() if re.search(r"TypeError|ReferenceError|is not a type|Binding loop", x) and ("AtomBar" in x or "Atom/" in x or "com.viviatech" in x)})
want("no QML errors", not errs, "\n".join(errs[:6]))
if "Traceback" in app:
    want("the commands ran", False, app[app.index("Traceback"):][:900])
print(f"logs: {N}/out")
sys.exit(1 if bad else 0)
PY
rc=$?
[ -n "$copy_to" ] && { mkdir -p "$copy_to"; cp -r "$N/out/." "$copy_to/"; }
exit $rc
