#!/bin/bash
# Every panel of the shell's sheet, in every material, in a nested Plasma: pictures to look at (is any light cut at the
# content's edge, does text read, does anything show a box of its own?). A panel is opened by the test probe
# (com.atom.test.probe, Bus topic "sheet"), so nothing is clicked; the shell runs under Shell.debug, so nothing acts.
#   tools/nested/look-sheets.sh OUTDIR [WALLPAPER]       -> OUTDIR/<material>-<panel>.png (WALLPAPER: default the main
#                                                           screen's palette as it is; else the one computed for it)
#   ATOM_MATERIALS="matte liquid"     which materials (default all seven)
#   ATOM_KINDS="claude calendar"      which panels (default all that open without a driver)
#   ATOM_SHEET_MS=300                 with the animations on, slowed down, and this long after a panel was asked for
#                                     (300: while it grows); without it they're off and every panel is at rest at once
#   ATOM_LIGHT=1                      with the light colours (light_ui)
#   ATOM_CHROME=light|dark            Plasma's own theme (default: as the palette; the other one is what a screen gets
#                                     beside a main screen of the other kind)
# Atom's own folders (settings, state, the wallpaper glass) are copies in a scratch folder here (bwrap): the real ones
# are only read.
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
mkdir -p "$1" && out=$(realpath "$1") || exit 2
wall=${2:+$(realpath "$2")}
state="$HOME/.local/state/rice"; conf="$HOME/.config/atom-plasma"; cache="$HOME/.cache/rice"
if [ -z "${ATOM_LOOK_INSIDE:-}" ]; then
    t=$(mktemp -d)
    trap 'rm -rf "$t"' EXIT
    mkdir -p "$t"/{state,conf,glass,glass-full,wall-fit} "$cache"/{glass,glass-full,wall-fit}
    main=$("$here/main-palette.sh") || exit 2
    cp "$main" "$t/state/palette-Virtual-0.json"
    cp "$state"/{palette,materials,displays}.json "$t/state/" 2>/dev/null
    cp "$conf/settings.json" "$t/conf/" 2>/dev/null
    cp "$cache"/glass/* "$t/glass/"; cp "$cache"/glass-full/* "$t/glass-full/"; cp "$cache"/wall-fit/* "$t/wall-fit/"
    exec 3>&1
    ATOM_LOOK_INSIDE="$t" bwrap --dev-bind / / --bind "$t/state" "$state" --bind "$t/conf" "$conf" \
        --bind "$t/glass" "$cache/glass" --bind "$t/glass-full" "$cache/glass-full" --bind "$t/wall-fit" "$cache/wall-fit" \
        "$0" "$out" ${wall:+"$wall"}
    exit $?
fi
t=$ATOM_LOOK_INSIDE
pal="$state/palette-Virtual-0.json"
if [ -n "$wall" ] || [ -n "${ATOM_LIGHT:-}" ]; then
    python3 - "$repo" "$pal" "$wall" "${ATOM_LIGHT:-}" <<'P' || exit 1
import json, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
from atom import screens, util
ss = screens.screens()
s = next((x for x in ss if x["main"]), ss[0])
s = dict(s, name="Virtual-0", w=1600, h=900, display=dict(s.get("display") or {}, scale=1, portrait=False))
wall = sys.argv[3] or json.loads(Path(sys.argv[2]).read_text())["_wallpaper"]
p = screens.screen_palette(s, Path(wall), dict(util.settings(), light_ui=bool(sys.argv[4])), desk={"media": False, "clawd": False, "theme": ""})
Path(sys.argv[2]).write_text(json.dumps(p, indent=2) + "\n")
print("palette", p.get("_mood"), p.get("_scheme"), p["primary"], p["tertiary"])
P
fi
wall=$(python3 -c "import json, sys; print(json.load(open(sys.argv[1]))['_wallpaper'])" "$pal")
{
    printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=org.kde.panel\nwallpaperplugin=org.kde.image\n\n'
    printf '[Containments][30]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=0\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n\n'
    n=2; ids=""
    for p in com.viviatech.shell com.atom.test.probe org.kde.plasma.panelspacer com.viviatech.claudeusage com.viviatech.geminiusage \
             com.viviatech.sysstats com.viviatech.network com.viviatech.storage com.viviatech.status com.viviatech.clock; do
        printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' $n $p
        ids="$ids${ids:+;}$n"; n=$((n + 1))
    done
    printf '[Containments][1][General]\nAppletOrder=%s\n' "$ids"
} > "$t/appletsrc"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
cp "$HOME/.cache/claude-usage.json" "$N/cache/" 2>/dev/null       # (the meters read it from the cache dir)
kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor $([ -n "$MS" ] && echo 6 || echo 0)
case $CHROME in light) plasma-apply-colorscheme BreezeLight ;; *) plasma-apply-colorscheme BreezeDark ;; esac > /dev/null 2>&1
start_plasma 8
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "desktops().forEach(d => { d.wallpaperPlugin = 'org.kde.image'; d.currentConfigGroup = ['Wallpaper', 'org.kde.image', 'General']; d.writeConfig('Image', 'file://$WALL') })" >/dev/null
sheet() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post sheet "{\"kind\":\"$1\"}" >/dev/null 2>&1; }
for i in 1 2 3; do notify-send -a "App $i" "Card $i" "Something happened" >/dev/null 2>&1; done
$F move 800 300 wait 6500
for m in $MATERIALS; do
    python3 - "$PAL" "$m" <<'P'
import json, os, sys
p = json.load(open(sys.argv[1]))
p["_materials"] = {k: sys.argv[2] for k in ("taskbar", "launcher", "sheets", "windows", "keyboard")}
p["_wallFade"] = {"ms": 0, "curve": "Linear"}
json.dump(p, open(sys.argv[1] + ".new", "w"))
os.replace(sys.argv[1] + ".new", sys.argv[1])
P
    sleep 1.5
    for k in $KINDS; do
        mark "$m $k"
        sheet "$k"; $F wait "${MS:-300}"; shot "$m-$k"
        [ -z "$MS" ] || { sheet ""; $F wait 3000; }
    done
done
stop_plasma
I
chmod +x "$t/inner.sh"
mats=${ATOM_MATERIALS:-solid satin aurora matte clear liquid none}
kinds=${ATOM_KINDS:-claude gemini stats network storage apps calendar control quick clipboard room gamekeeper}
chrome=${ATOM_CHROME:-$(python3 -c "import json, sys; print(json.load(open(sys.argv[1]))['_scheme'])" "$pal")}
secs=$(( 60 + $(wc -w <<< "$mats") * $(wc -w <<< "$kinds") * 4 ))
N=$(WALL="$wall" PAL="$pal" MATERIALS="$mats" KINDS="$kinds" MS="${ATOM_SHEET_MS:-}" CHROME="$chrome" "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" $secs | tail -1)
cp "$N"/out/*.png "$out/"
grep -E "no panel for|TypeError|ReferenceError|Binding loop" "$N/out/plasmashell.log" | grep -iE "atom|rice|viviatech" | sort -u | head
echo "logs: $N/out"
