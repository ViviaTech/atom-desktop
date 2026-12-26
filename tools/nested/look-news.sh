#!/bin/bash
# The notifications in every state, over a page of text, in a nested Plasma: pictures to look at. A pretend app
# (newsapp.py) sends the messages and runs a file copy; the shell runs under Shell.debug, so nothing acts.
#   tools/nested/look-news.sh OUTDIR          -> OUTDIR/<material>-<state>.png
#   ATOM_MATERIALS="matte liquid"     which materials (default: clear satin matte liquid solid)
#   ATOM_LIGHT=1                      with the light colours (light_ui)
#   ATOM_PAGE=dark                    over a dark page
# Atom's own folders are an overlay in there (run.sh's ATOM_NESTED_LOCK): the real ones are only read.
set -u
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$1" && out=$(realpath "$1") || exit 2
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export MAIN_PAL=$("$here/main-palette.sh") MATERIALS="${ATOM_MATERIALS:-clear satin matte liquid solid}" LIGHT="${ATOM_LIGHT:-}" PAGE="${ATOM_PAGE:-}"
repo=$(cd "$here/../.." && pwd)
source "$here/news.sh"
[ -z "$LIGHT" ] || { light_palette "$t/light.json" && export MAIN_PAL="$t/light.json"; } || exit 1
{
    printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=org.kde.panel\nwallpaperplugin=org.kde.image\n\n'
    printf '[Containments][30]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=0\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n\n'
    n=2; ids=""
    for p in com.viviatech.shell com.atom.test.probe org.kde.plasma.panelspacer com.viviatech.sysstats com.viviatech.status com.viviatech.clock; do
        printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' $n $p
        ids="$ids${ids:+;}$n"; n=$((n + 1))
    done
    printf '[Containments][1][General]\nAppletOrder=%s\n' "$ids"
} > "$t/appletsrc"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/news.sh"
palette
kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor 0
[ -n "$LIGHT" ] && plasma-apply-colorscheme BreezeLight >/dev/null 2>&1 || plasma-apply-colorscheme BreezeDark >/dev/null 2>&1
start_plasma 8
news_start
qml6 "$REPO/tools/nested/page.qml" $PAGE >> "$A" 2>&1 & page=$!
$F move 500 400 wait 2500
island() { grep -o "ATOM island $1 at [0-9]* [0-9]*" "$L" | tail -1 | awk '{print $5, $6}'; }
at() { grep -o "ATOM news at $1 [0-9]* [0-9]*" "$L" | tail -1 | awk '{print $(NF-1), $NF}'; }
for m in $MATERIALS; do
    material "$m"; sleep 1.2
    mark "$m"
    app '{"say":"a1","app":"ZapZap","icon":"com.rtosta.zapzap","title":"Ana","text":"Are we still on for tonight? I booked the table for half past eight, and the others said they come straight from work, so we might be six. Bring the photos from the summer if you find them.","reply":true,"buttons":{"read":"Mark as read"}}'
    app '{"say":"u1","app":"Updates","title":"14 updates are ready","text":"The system and 3 apps"}'
    app '{"job":"copy","title":"Copying","totalFiles":1,"processedFiles":0,"totalBytes":4000000000,"processedBytes":1200000000,"speed":23300000,"percent":30,"descriptionLabel1":"Source","descriptionValue1":"/home/user/Videos/Holiday video.mkv","descriptionLabel2":"Destination","descriptionValue2":"/run/media/user/USB stick/Holiday video.mkv","destUrl":"file:///run/media/user/USB stick"}'
    $F wait 1000; shot "$m-cards"
    $F move $(island control) click wait 900; shot "$m-beside"
    $F key 1 wait 300
    for i in 1 2 3 4; do app "{\"say\":\"r$i\",\"app\":\"ZapZap\",\"icon\":\"com.rtosta.zapzap\",\"title\":\"Rui\",\"text\":\"Sent you the file, number $i of a few\",\"reply\":true,\"buttons\":{\"read\":\"Mark as read\"}}"; done
    app '{"say":"n1","app":"Discord","icon":"discord","title":"#general · Nuno","text":"pushed the new build, check it out when you have a minute"}'
    $F wait 400
    $F move $(island notifications) click wait 1300; shot "$m-panel"
    $F key 108 wait 150 key 108 wait 150 key 108 wait 150 key 28 wait 700; shot "$m-open"
    $F key 28 wait 500 type "on my way" wait 300; shot "$m-answer"
    $F key 1 wait 400 key 1 wait 500
    app '{"end":"copy"}'; $F wait 300
done
kill $page $newsapp; stop_plasma
I
chmod +x "$t/inner.sh"
N=$(ATOM_NESTED_LOCK=1 ATOM_NESTED_ID=${ATOM_NESTED_ID:-looknews} "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" $(( 60 + 25 * $(wc -w <<< "$MATERIALS") )) | tail -1)
cp "$N"/out/*.png "$out/"
grep -E "no panel for|TypeError|ReferenceError|Binding loop|Cannot|Unable" "$N/out/plasmashell.log" | grep -iE "atom|rice|viviatech" | sort -u | head
echo "logs: $N/out"
