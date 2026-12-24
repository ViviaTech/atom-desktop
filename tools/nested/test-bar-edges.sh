#!/bin/bash
# The taskbar on the other edges of the screen (left, right with a thick bar, top), full of widgets: everything is there, nothing runs into
# its neighbour, and panels and message cards stand beside the bar (under it, at the top), on the screen and never over it. A click on a
# second island opens that one's panel.
#   tools/nested/test-bar-edges.sh          (three sessions side by side, no system bus)
set -u
cd "$(dirname "$0")/../.." || exit 1
out=$(mktemp -d /tmp/atom-bar-edges.XXXXXX)
note="$out/note.sh"
printf '#!/bin/sh\nnotify-send -a Dolphin -t 9000 "Copied" "All 12 files are there"\n' > "$note"; chmod +x "$note"
export ATOM_NESTED_LOCK=1 ATOM_LOOK_EMPTY=1
id=${ATOM_NESTED_ID:-edges}
# (the places clicked: a meter, then the Control Center's glyphs)
ATOM_NESTED_ID=$id-l ATOM_LOOK_EDGE=left ATOM_LOOK_PINS=15 tools/nested/look-bar.sh "$out/left" click:26,594 click:26,766 "run:$note" wait:900 > "$out/left.txt" 2>&1 &
ATOM_NESTED_ID=$id-r ATOM_LOOK_EDGE=right ATOM_LOOK_THICK=76 ATOM_LOOK_PINS=8 tools/nested/look-bar.sh "$out/right" sheet:network sheet:control "run:$note" wait:900 > "$out/right.txt" 2>&1 &
ATOM_NESTED_ID=$id-t ATOM_LOOK_EDGE=top ATOM_LOOK_PINS=6 tools/nested/look-bar.sh "$out/top" sheet:network click:1568,40 "run:$note" wait:900 > "$out/top.txt" 2>&1 &
wait
python3 - "$out" <<'P'
import json, re, sys
from pathlib import Path
bad = 0
def check(ok, what, more=""):
    global bad
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"   {more}"))
    bad += not ok
for edge, thick in (("left", 52), ("right", 76), ("top", 52)):
    log = Path(sys.argv[1], edge, "plasmashell.log").read_text(errors="replace") if Path(sys.argv[1], edge, "plasmashell.log").exists() else ""
    reports = re.findall(r"ATOM bar \d+ (\{.*\})", log)
    if not reports:
        check(False, f"{edge}: the bar came up"); continue
    r = json.loads(reports[-1])
    check(r["horizontal"] == (edge == "top") and r["thickness"] == thick, f"{edge}: the bar stands there, {thick} thick", (r["horizontal"], r["thickness"]))
    isl = sorted((i for i in r["islands"] if i["len"] > 0), key=lambda i: i["pos"])
    check(all(a["pos"] + a["len"] <= b["pos"] + 1 for a, b in zip(isl, isl[1:])) and isl[0]["pos"] >= -1 and isl[-1]["pos"] + isl[-1]["len"] <= r["length"] + 1,
          f"{edge}: no island runs into the next, or off the bar", [(i["id"], i["pos"], i["len"]) for i in isl])
    there = {it[1].rsplit(".", 1)[1] for i in isl for it in i["items"] if it[4 if edge == "top" else 5] > 8}
    want = {"launcher", "glimpse", "claudeusage", "sysstats", "network", "storage", "status", "tiling", "session", "clock"}
    check(want <= there, f"{edge}: every widget shows", want - there)
    check((r["squeeze"] < 1) == (edge == "right"), f"{edge}: drawn smaller only where it can't fit otherwise", (r["fitStep"], r["squeeze"], r["fitNeeds"], r["length"]))
    sheets = {k: tuple(map(int, v)) for k, *v in re.findall(r"ATOM sheet at (\w+) (-?\d+) (-?\d+) (\d+) (\d+)", log)}
    strip = r["origin"][1]
    clear = {"left": lambda x, y, w, h: x >= thick, "right": lambda x, y, w, h: x + w <= 1920 - thick, "top": lambda x, y, w, h: y >= strip + thick}[edge]
    for kind in ("network", "control"):
        s = sheets.get(kind)
        check(bool(s), f"{edge}: the {kind} panel opened", sheets)
        if s:
            check(clear(*s) and s[0] >= 0 and s[1] >= 0 and s[0] + s[2] <= 1920 and s[1] + s[3] <= 1080, f"{edge}: beside the bar, whole on the screen", s)
    cards = [(int(x), int(y)) for x, y in re.findall(r"ATOM card at card Copied (-?\d+) (-?\d+)", log)]
    check(bool(cards), f"{edge}: the message shows")
    if cards:
        x, y = cards[-1]
        check(clear(x - 190, y - 30, 380, 60) and 0 < x < 1920 and 30 < y < 1050, f"{edge}: its card is on the screen and off the bar", cards[-1])
    errors = sorted(set(re.findall(r"^.*(?:TypeError|ReferenceError|Binding loop).*$", log, re.M)))
    check(not errors, f"{edge}: no errors", errors[:3])
sys.exit(bad > 0)
P
code=$?
[ $code = 0 ] && rm -r "${out:?}" || echo "logs: $out"
exit $code
