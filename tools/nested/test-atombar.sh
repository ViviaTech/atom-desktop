#!/bin/bash
# The Atom Bar's container (plasmoids/com.viviatech.bar, qml/AtomBar; docs/taskbar/LEDGER.md P1.1) in a nested
# Plasma: a bottom bar on the Atom container with islands in all three zones (Atom widgets, KDE's own digital
# clock, test widgets), then a second bar made by Plasma's scripting on the top edge, then a widget removed by
# script. The bars log their islands under Shell.debug ("ATOM bar ID {...}"); the checks read those lines.
#   tools/nested/test-atombar.sh [OUT_DIR]      (copies the log and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
t=$(mktemp -d)
layout='{"version":1,"zones":{"start":[{"id":"a","items":[2],"props":{}}],"center":[{"id":"b","items":[4],"props":{}}],"end":[{"id":"clocks","items":[3,5],"props":{}}]},"stash":[]}'
cat > "$t/appletsrc" <<EOF
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=com.viviatech.bar
wallpaperplugin=org.kde.image

[Containments][1][Applets][2]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][Applets][3]
immutability=1
plugin=org.kde.plasma.digitalclock

[Containments][1][Applets][4]
immutability=1
plugin=com.atom.test.islandb

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.clock

[Containments][1][General]
AppletOrder=2;4;3;5
Layout=$layout

[Containments][10]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
EOF
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=48\n' > "$N/config/plasmashellrc"
start_plasma 12
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }
mark "loaded"; shot loaded
js 'var p = new Panel("com.viviatech.bar"); p.location = "top"; p.height = 40; p.addWidget("com.atom.test.islandc"); p.addWidget("org.kde.plasma.digitalclock"); print("made " + p.id + " " + p.type + " " + p.location)' >> "$N/out/app.log"
sleep 4
mark "scripted"; shot scripted
js 'print(panels().map(p => p.id + ":" + p.type + "@" + p.location + "=" + p.widgetIds.length).join(" "))' >> "$N/out/app.log"
js 'panelById(1).widgets().filter(w => w.type === "com.atom.test.islandb").forEach(w => w.remove()); print("removed")' >> "$N/out/app.log"
sleep 3
mark "removed"; shot removed
stop_plasma
cp "$N/config/plasma-org.kde.plasma.desktop-appletsrc" "$N/out/appletsrc.after"
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 90 | tail -1)
L="$N/out/plasmashell.log"
python3 - "$N" <<'PY'
import json, re, sys
N = sys.argv[1]
log = open(f"{N}/out/plasmashell.log", errors="replace").read()
app = open(f"{N}/out/app.log", errors="replace").read() if __import__("os").path.exists(f"{N}/out/app.log") else ""
def phase(name):        # the text between a mark and the next one
    m = re.split(r"qml: ATOM ## ", log)
    return next((x for x in m if x.startswith(name)), "")
def last(text, bar):
    found = [json.loads(x) for x in re.findall(r"ATOM bar %s (\{.*\})" % bar, text)]
    return found[-1] if found else None
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + info) if info and not ok else ""))
    fail |= not ok
b = last(log.split("ATOM ## scripted")[0], 1)
check("the bottom bar laid out", b is not None)
if b:
    isl = {i["id"]: i for i in b["islands"]}
    plug = lambda i: [x[1] for x in isl[i]["items"]]
    check("no Plasma background", b["background"] == 0, b["background"])
    check("horizontal, 48 thick", b["horizontal"] and b["thickness"] == 48, b)
    check("start island at the start", isl["a"]["pos"] == 0 and isl["a"]["len"] > 0, isl["a"])
    check("end island ends at the bar's end", abs(isl["clocks"]["pos"] + isl["clocks"]["len"] - b["length"]) <= 1, isl["clocks"])
    mid = isl["b"]["pos"] + isl["b"]["len"] / 2
    check("centre island centred", abs(mid - b["length"] / 2) <= 1, isl["b"])
    check("KDE's clock and Atom's in one island", plug("clocks") == ["org.kde.plasma.digitalclock", "com.viviatech.clock"], plug("clocks"))
    sizes = [x[4] for x in isl["clocks"]["items"]]
    check("every widget got a size", all(w > 0 for w in sizes), sizes)
s = last(log, 11) or next((last(log, i) for i in range(2, 40) if i not in (1, 10) and last(log, i)), None)
made = re.search(r"made (\d+) (\S+) (\S+)", app)
check("scripting made a bar on the Atom container", bool(made) and made.group(2) == "com.viviatech.bar" and made.group(3) == "top", app[:300])
if made:
    s = last(log, made.group(1))
    check("its widgets landed in it", s is not None and sum(len(i["items"]) for i in s["islands"]) == 2, s)
r = last(log, 1)
check("a removed widget leaves its island", r is not None and "b" not in [i["id"] for i in r["islands"]] and "removed" in app, r)
after = open(f"{N}/out/appletsrc.after").read() if __import__("os").path.exists(f"{N}/out/appletsrc.after") else ""
m = re.search(r"\[Containments\]\[1\]\[General\][^\[]*AppletOrder=([^\n]*)\n(?:[^\[]*\n)?Layout=([^\n]*)", after)
check("the layout and KDE's order saved", bool(m) and m.group(1) == "2;3;5" and '"clocks"' in m.group(2), m.group(0) if m else after[-600:])
errs = [l for l in log.splitlines() if ("AtomBar" in l or "com.viviatech.bar" in l) and ("rror" in l or "TypeError" in l or "ReferenceError" in l or "Cannot" in l)]
check("no QML errors from the bar", not errs, "\n".join(errs[:8]))
sys.exit(fail)
PY
rc=$?
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp "$N"/out/* "$copy_to"/ 2>/dev/null
echo "shots and log: $N/out"
exit $rc
