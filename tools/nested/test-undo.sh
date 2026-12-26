#!/bin/bash
# The way back (atom/undo.py), for real: a nested Plasma with Atom bars, whose whole home is a
# throwaway one, so rice.py and the Customize page do what they say instead of saying it (home.sh). Two wallpapers,
# colours picked by hand, a taskbar style, materials and sizes; then changes, each undone and redone, and all there is of
# the look compared with what it was: the settings, the colours, the saved looks, each screen's wallpaper as plasmashell
# has it, the bars. Two sessions side by side: `cli`, two screens and rice.py, and `page`, one screen and Customize (a mood with Enter,
# Ctrl+Z, Ctrl+Shift+Z, a controller's A and ≡, a click on Undo, a slider walked with the arrows: one step, and a step's
# own row under Changes).
#   tools/nested/test-undo.sh [OUT_DIR]        (ATOM_NESTED_RUNS="cli": only that one)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
export ATOM_NESTED_LOCK=1        # (nothing real is written, and no system bus)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
python3 - "$t" <<'PY'
import json, sys
from pathlib import Path
from PIL import Image
t = Path(sys.argv[1])
(t / "home/Pictures/Wallpapers").mkdir(parents=True)
for n, (a, b) in {"dusk": ((24, 20, 60), (240, 90, 120)), "moss": ((10, 40, 30), (150, 220, 120)), "sea": ((8, 30, 60), (80, 200, 240)),
                  "ember": ((50, 14, 10), (250, 160, 60))}.items():
    im = Image.new("RGB", (16, 9))
    im.putdata([tuple(round(a[c] + (b[c] - a[c]) * (x / 16 * 0.4 + y / 9 * 0.6)) for c in range(3)) for y in range(9) for x in range(16)])
    im.resize((1600, 900), Image.BICUBIC).save(t / f"home/Pictures/Wallpapers/{n}.png")
out = []
for c, screen in ((1, 0), (21, 1)):
    layout = {"version": 1, "zones": {"start": [{"id": "go", "items": [c + 1], "props": {"role": "jewel"}}], "center": [],
                                      "end": [{"id": "time", "items": [c + 2], "props": {}}]}, "stash": []}
    out.append(f"[Containments][{c}]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen={screen}\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n")
    out.append(f"[Containments][{c}][Applets][{c + 1}]\nimmutability=1\nplugin=com.viviatech.launcher\n")
    out.append(f"[Containments][{c}][Applets][{c + 2}]\nimmutability=1\nplugin=com.viviatech.clock\n")
    out.append(f"[Containments][{c}][General]\nAppletOrder={c + 1};{c + 2}\nLayout={json.dumps(layout, separators=(',', ':'))}\nStyle=islands\n")
for c, s in ((40, 0), (41, 1)):
    out.append(f"[Containments][{c}]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen={s}\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n")
(t / "appletsrc").write_text("\n".join(out))
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/home.sh"
WALLS=$T/home/Pictures/Wallpapers own_home
start_plasma 10
W=$HOME/Pictures/Wallpapers
state() {
    flock -w 90 "$HOME/.local/state/rice/rice.lock" true
    sleep 0.6
    python3 - "$1" "$REPO" >> "$N/out/states" <<'PY'
import json, sys, time
sys.path.insert(0, sys.argv[2])
from atom import bar, presets, screens, undo, util
ss = screens.screens()
print(json.dumps({"name": sys.argv[1], "settings": {k: v for k, v in util.load_json(util.SETTINGS, {}).items() if v != {}},
                  "colours": presets.overrides(), "lead": util.text(presets.LEAD), "looks": presets.presets(), "theme": presets.current_wallpaper(),
                  "images": {s["name"]: s["image"] for s in ss}, "bars": {i: b for i, b in sorted(bar.looks(ss).items())},
                  "accent": {s["name"]: (util.load_json(util.STATE / f"palette-{s['name']}.json") or {}).get("primary") for s in ss},
                  "steps": [s["what"] for s in undo.load()["steps"]]}))
PY
}
back() { rm -f "$HOME/.local/state/rice/undo.json"; }
R launcher size 1.1
R "$W/dusk.png" --screen all
R theme set --screen Virtual-0 --mood neon --primary '#ff5577'
R bar style --bar all bubbles
R material --screen Virtual-0 --part taskbar satin
R look save first
back
state start
shot start
if [ "$PART" = cli ]; then      # one change at a time, then a whole look over it
R "$W/sea.png" --screen Virtual-0;  state wallpaper;  R undo;  state start.wallpaper;  R redo;  state wallpaper.redo;  R undo
R bar style --screen Virtual-0 drawer;  state bar;  R undo;  state start.bar
R ui set --size 1.25;  state size;  R undo;  state start.size
R material --screen Virtual-1 liquid;  state material;  R undo;  state start.material
R next --screen all;  R next --screen all;  R theme set --mood void;  state walked;  R undo;  R undo;  state start.walked
R "$W/moss.png" --screen all;  R selector glide;  R launcher size 1.4;  R bar style --bar all drawer;  R look save second
back
state second
R look load first;  state loaded;  R undo;  state second.loaded
R look delete first;  state deleted;  R undo;  state second.deleted
else                            # on the Customize page
leave() { for _ in 1 2 3; do $F key 1 wait 900; done; }
pad() { python3 "$REPO/tools/nested/pad.py" "$1"; sleep 1.2; }
listen
customize colours; sleep 2.6; state page
K 106 106 106; shot colours
K 28; sleep 1; state mood
undo; state page.mood; shot undone
redo; state mood.redo
undo; state page.again
pad south; state mood.pad           # (a controller: A on the same one, then its menu button)
pad start; state page.pad
K 28; sleep 1; press "Undo"; state page.click
leave; back
customize launcher; sleep 2.6
for _ in $(seq 12); do [ "$(focus)" = "Size" ] && break; $F key 108 wait 300; done
for _ in 1 2 3 4; do $F key 106 wait 250; done; sleep 1; state slid; shot slid
undo; state page.slid
leave; back
R "$W/sea.png" --screen all;  state sea
R material --screen all satin;  state sea.satin
new="New wallpaper. The colours you picked went with the old one."
customize past; sleep 2.6; shot steps       # (each change's row goes back to before it; its button takes back that one alone)
K 108 108 106; [ "$(focus)" = "Take back only: $new" ] && K 28; sleep 1.5; state sea.only
undo; state sea.again
press "$new"; sleep 1.5; state page.card; shot went-back
leave
fi
stop_plasma
I
chmod +x "$t/inner.sh"
for part in ${ATOM_NESTED_RUNS:-cli page}; do
    T="$t" PART=$part ATOM_NESTED_ID=undo-$part ATOM_NESTED_OUTPUTS=$([ $part = cli ] && echo 2 || echo 1) "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 150 | tail -1 > "$t/$part" &
done
wait
rc=0
for part in ${ATOM_NESTED_RUNS:-cli page}; do
N=$(cat "$t/$part")
python3 - "$N" "$part" <<'PY'
import json, sys
from pathlib import Path
N = Path(sys.argv[1])
rice = (N / "out/rice.log").read_text() if (N / "out/rice.log").exists() else ""
log = (N / "out/plasmashell.log").read_text(errors="replace")
bad = 0
def want(what, ok, seen=""):
    global bad
    bad += not ok
    print(("ok   " if ok else "FAIL ") + what + (f"\n     {seen}" if not ok and seen else ""))
S = {}
for line in (N / "out/states").read_text().splitlines():
    d = json.loads(line)
    S[d.pop("name")] = d
def differ(a, b):
    return {k: (S[a][k], S[b][k]) for k in S[a] if k != "steps" and S[a][k] != S[b][k]} if a in S and b in S else "missing: " + ", ".join(x for x in (a, b) if x not in S)
def same(what, a, b):
    d = differ(a, b)
    want(what, d == {}, json.dumps(d)[:900])
def changed(what, a, b, *parts):
    d = differ(a, b)
    want(what, isinstance(d, dict) and set(parts) <= set(d), f"changed only {sorted(d) if isinstance(d, dict) else d}")
if sys.argv[2] == "cli":
  changed("a wallpaper: the screen shows it, the colours picked by hand went", "start", "wallpaper", "images", "colours", "theme", "accent")
  same("undone: wallpaper, colours, palette, all as it was", "start", "start.wallpaper")
  same("redone: the new one again", "wallpaper", "wallpaper.redo")
  changed("another taskbar style", "start", "bar", "bars")
  same("undone", "start", "start.bar")
  changed("another taskbar size", "start", "size", "settings")
  same("undone", "start", "start.size")
  changed("another material", "start", "material", "settings")
  same("undone", "start", "start.material")
  changed("twice next, then a mood", "start", "walked", "images", "colours")
  want("one step for the walk, one for the mood", S.get("walked", {}).get("steps") == ["the new wallpaper", "the change to the mood"], S.get("walked", {}).get("steps"))
  same("undone in two", "start", "start.walked")
  changed("a look loaded over everything", "second", "loaded", "images", "bars", "settings", "colours", "theme")
  same("undone: everything back", "second", "second.loaded")
  changed("a look deleted", "second", "deleted", "looks")
  same("undone: it's back", "second", "second.deleted")
else:
  changed("the Customize page: a mood, with Enter", "page", "mood", "colours")
  same("Ctrl+Z: as it was", "page", "page.mood")
  same("Ctrl+Shift+Z: the mood again", "mood", "mood.redo")
  same("Ctrl+Z again", "page", "page.again")
  same("with a controller: A", "mood", "mood.pad")
  same("and ≡ takes it back", "page", "page.pad")
  same("a click on Undo", "page", "page.click")
  changed("the launcher's size, four steps of the slider", "page", "slid", "settings")
  want("one step", S.get("slid", {}).get("steps") == ["the change to the launcher's size"], S.get("slid", {}).get("steps"))
  same("Ctrl+Z: as it was before the first", "page", "page.slid")
  changed("a new wallpaper", "page", "sea", "images", "colours")
  changed("its button under Changes: only that one is taken back", "sea.satin", "sea.only", "images", "colours")
  d = differ("page", "sea.only")
  want("...and the material that came after it stays", isinstance(d, dict) and set(d) == {"settings"}, d)
  same("Ctrl+Z: that one too", "sea.satin", "sea.again")
  same("its row: back to before it, and what came after", "page", "page.card")
lost = (N / "out/lost").read_text() if (N / "out/lost").exists() else ""
want("everything it pressed was there", not lost, lost)
failed = [l for l in rice.splitlines() if l.startswith("exit ") and not l.startswith("exit 0")]
want("every command worked", not failed, "\n     ".join(failed[:6]))
errs = sorted({l for l in log.splitlines() if ("Error" in l or "is not defined" in l or "not a type" in l) and "LogoutPrompt" not in l and ("launcher" in l or "/Rice/" in l or "/Atom/" in l)})
want("no QML errors", not errs, "\n     ".join(errs[:6]))
print(f"logs: {N}/out")
sys.exit(1 if bad else 0)
PY
[ $? = 0 ] || rc=1
[ -n "$copy_to" ] && { mkdir -p "$copy_to/$part"; cp -r "$N/out/." "$copy_to/$part/"; }
rm -rf "${N:?}/home"
done
exit $rc
