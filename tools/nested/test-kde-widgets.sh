#!/bin/bash
# The settings of every KDE widget installed here, as the Customize page reads them (qml/Atom/customize/widget/Reader.qml): each is put on a
# taskbar in a nested Plasma and each of its pages opened. What the page says of them is checked: every one opens, every control has a row
# that draws it, none is nameless.
#   tools/nested/test-kde-widgets.sh [OUT_DIR] [WIDGET...]      (with widgets: only those; OUT_DIR gets what was read, widgets.json)
set -u
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-}; [ $# -gt 0 ] && shift
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID=${ATOM_NESTED_ID:-kdewidgets} ATOM_NESTED_W=${ATOM_NESTED_W:-1920} ATOM_NESTED_H=${ATOM_NESTED_H:-1080}
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir "$t/walls"
python3 - "$t" "$here/../.." "$@" <<'PY'
import json, sys
from pathlib import Path
t, repo, only = Path(sys.argv[1]), sys.argv[2], sys.argv[3:]
from PIL import Image
Image.new("RGB", (1600, 900), (30, 40, 70)).save(t / "walls/plain.png")
sys.path.insert(0, repo)
from atom import widgets
(t / "widgets").write_text("\n".join(w["id"] for w in widgets.widgets() if w["group"] == "kde" and (not only or any(o in w["id"] for o in only))) + "\n")
layout = {"version": 1, "zones": {"start": [{"id": "go", "items": [2], "props": {}}, {"id": "probe", "items": [3], "props": {}}], "center": [], "end": []}, "stash": []}
(t / "appletsrc").write_text(f"""[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=com.viviatech.bar
wallpaperplugin=org.kde.image

[Containments][1][Applets][2]
immutability=1
plugin=com.viviatech.launcher

[Containments][1][Applets][3]
immutability=1
plugin=com.atom.test.probe

[Containments][1][General]
AppletOrder=2;3
Layout={json.dumps(layout, separators=(',', ':'))}
Style=islands

[Containments][90]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
""")
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/deck.sh"
deck_home
start_plasma 9
R "$HOME/Pictures/Wallpapers/plain.png" --screen all
list=$(python3 -c "import json, sys; print(json.dumps(open(sys.argv[1]).read().split()))" "$LIST")
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "locked = false; var b = panelById(1); print(JSON.stringify($list.map(function (t) { var w = b.addWidget(t); return w ? [w.id, t] : [0, t]; })))" > "$N/out/ids.json"
sleep 6
python3 - "$N/out/ids.json" "$L" "$REPO" <<'PY'
import json, subprocess, sys, time
ids, log, repo = json.load(open(sys.argv[1])), sys.argv[2], sys.argv[3]
def said(widget, page):
    for line in reversed(open(log, errors="replace").read().split("\n")):
        if "ATOM customize widget {" in line:
            d = json.loads(line.split("ATOM customize widget ", 1)[1])
            if d["widget"] == widget and d["page"] == page:
                return d
def go(i, page):
    subprocess.run([sys.executable, repo + "/rice.py", "customize", "taskbar", str(i), "--tab", str(page), "--screen", "Virtual-0"])
subprocess.run([sys.executable, repo + "/rice.py", "customize", "taskbar", "--screen", "Virtual-0"])
time.sleep(4)
for i, widget in ids:
    page, pages = 0, 1
    while i and page < pages:
        go(i, page)
        end = time.time() + 2.5
        while not (d := said(widget, page)) and time.time() < end:
            time.sleep(0.1)
        if not d:
            break
        time.sleep(0.7)
        pages, page = len(d["pages"]), page + 1
        subprocess.run([sys.executable, repo + "/rice.py", "customize", "taskbar", "--screen", "Virtual-0"])
PY
stop_plasma
I
chmod +x "$t/inner.sh"
N=$(LIST="$t/widgets" WALLS="$t/walls" "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 400 | tail -1)
if [ -n "$out" ]; then mkdir -p "$out"; cp "$N"/out/*.log "$N/out/ids.json" "$out"/; fi
python3 - "$N/out" "${out:-$t}" <<'PY'
import collections, json, sys
from pathlib import Path
log = (Path(sys.argv[1]) / "plasmashell.log").read_text(errors="replace")
ids = json.loads((Path(sys.argv[1]) / "ids.json").read_text())
read = {}
for line in log.split("\n"):
    if "ATOM customize widget {" in line:
        d = json.loads(line.split("ATOM customize widget ", 1)[1])
        read[d["widget"], d["page"]] = d
(Path(sys.argv[2]) / "widgets.json").write_text(json.dumps(list(read.values()), indent=1, ensure_ascii=False))
bad, n = [], collections.Counter()
for (w, page), d in sorted(read.items()):
    if d["trouble"]:
        bad.append(f"{w} {d['pages'][page]}: {d['trouble'][:160]}")
    elif not d["rows"] and d["pages"]:
        bad.append(f"{w} {d['pages'][page]}: nothing on it")
    for r in d["rows"]:
        n[r["kind"]] += 1
        if r["kind"] not in ("label", "message", "list", "grid", "radio") and not (r.get("name") or r.get("under") or r.get("hint") or r["section"]):
            bad.append(f"{w} {d['pages'][page]}: a {r['kind']} without a name: {json.dumps(r)[:140]}")
print(len(ids), "widgets,", sum(not i for i, _ in ids), "refused;", len({w for (w, _), d in read.items() if d["pages"]}), "with settings,", sum(bool(d["pages"]) for d in read.values()), "pages:", dict(n))
print("\n".join("  " + b for b in bad))
PY
grep -E "ReferenceError|TypeError|is not a type|Unable to assign|Cannot" "$N/out/plasmashell.log" | grep -v "org.kde" | sort | uniq -c | sort -rn | head -12
