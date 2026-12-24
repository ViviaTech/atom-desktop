# For the notification tests (look-news.sh, test-news.sh). Outside: light_palette FILE makes the palette of a light screen.
# In their inner scripts, sourced after env.sh:
#   A                the pretend apps' log
#   palette          this session's own copy of $MAIN_PAL, for its screen
#   material NAME    every surface in that material, with what Atom adds to it by itself (not this machine's choices)
#   news_start       newsapp.py, listening; app JSON: one line to it
#   sheet KIND       opens a panel by the test probe ("" closes)
A="${N:-}/out/app.log"
PAL="$HOME/.local/state/rice/palette-Virtual-0.json"
palette() { cp "$MAIN_PAL" "$PAL"; }
# (worked out before the session: in there Atom finds no screens. What it would write goes to an overlay)
light_palette() {
    local as=(bwrap --dev-bind / /) d
    for d in "$HOME/.cache/rice" "$HOME/.local/state/rice"; do as+=(--overlay-src "$d" --tmp-overlay "$d"); done
    "${as[@]}" python3 - "$repo" > "$1" <<'P'
import json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from atom import screens, util
ss = screens.screens()
s = next((x for x in ss if x["main"]), ss[0])
s = dict(s, name="Virtual-0", w=1600, h=900, display=dict(s.get("display") or {}, scale=1, portrait=False))
wall = Path.home() / "Pictures/Wallpapers/wallhaven-2yzoly.png"       # (the light one of tools/nested/test-control.sh)
print(json.dumps(screens.screen_palette(s, wall, dict(util.settings(), light_ui=True), desk={"media": False, "clawd": False, "theme": ""})))
P
}
material() {
    python3 - "$PAL" "$1" <<'P'
import json, os, sys
p = json.load(open(sys.argv[1]))
p["_materials"] = {k: sys.argv[2] for k in ("taskbar", "launcher", "sheets", "windows", "keyboard")}
p["_places"] = {}
p["_wallFade"] = {"ms": 0, "curve": "Linear"}
json.dump(p, open(sys.argv[1] + ".new", "w"))
os.replace(sys.argv[1] + ".new", sys.argv[1])
P
}
news_start() {
    mkfifo "$N/news"
    python3 "$REPO/tools/nested/newsapp.py" "$N/news" >> "$A" 2>&1 & newsapp=$!
    exec 7<> "$N/news"
    sleep 1
}
app() { printf '%s\n' "$1" >&7; sleep 0.15; }
sheet() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post sheet "{\"kind\":\"$1\"}" >/dev/null 2>&1; }
