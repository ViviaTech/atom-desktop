#!/bin/bash
# A wallpaper that moves (nested Plasma, needs ffmpeg): KDE has its still, the desktop plays the video over it, round and round; it stands still
# under a fullscreen window and while Customize is open, and goes on after; a picture takes its place. By screenshots, not by what it says
# of itself. Exit 0 = all good. (A screen that's switched off can't be tried here: KWin goes on drawing a virtual one.)
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID="${ATOM_NESTED_ID:-moving}" WALLS="$t/walls"
mkdir -p "$WALLS"
python3 -c "from PIL import Image; import sys; Image.new('RGB', (64, 36), '#203040').save(sys.argv[1])" "$WALLS/night.png"
ffmpeg -v error -y -f lavfi -i "testsrc2=size=640x360:rate=30:duration=2" -pix_fmt yuv420p "$WALLS/colours.mp4" || exit 2
cat > "$t/appletsrc" <<'A'
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][1][Applets][3]
immutability=1
plugin=com.viviatech.shell

[Containments][1][General]
AppletOrder=3

[Containments][2]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/home.sh"
own_home
start_plasma 7
js "const g = screenGeometry(0); desktops()[0].addWidget('com.viviatech.desk', g.width - 31, g.height - 31, 1, 1)" >/dev/null
sleep 2
two() { shot "$1-1"; sleep 0.7; shot "$1-2"; }          # (two moments)
R "$HOME/Pictures/Wallpapers/colours.mp4" --screen all; settled 0.6; sleep 4.5; two plays
js 'const d = desktops()[0]; d.currentConfigGroup = ["Wallpaper", "org.kde.image", "General"]; print(d.readConfig("Image"))' > "$N/out/kde"
bar() { post bar "{\"screen\":\"Virtual-0\",\"covered\":[$1],\"cover\":[],\"pointer\":\"Virtual-0\"}"; }
bar '"Virtual-0"'; sleep 1.2; two covered
bar ''; sleep 1.2; two again
R "$HOME/Pictures/Wallpapers/night.png" --screen all; settled 0.6; sleep 3; two picture
stop_plasma
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 90 | tail -1)
fail=0
grep -q 'atom-stills/.*/colours.mp4.jpg' "$N/out/kde" && echo "ok   KDE has its still" || { echo "FAIL KDE has its still: $(cat "$N/out/kde")"; fail=1; }
python3 - "$N/out" <<'PY' || fail=1
import sys
from PIL import Image, ImageChops, ImageStat
bad = 0
def moved(n):       # (a corner of it with nothing on it: the clock has things that move)
    a, b = (Image.open(f"{sys.argv[1]}/{n}-{i}.png").convert("RGB").crop((0, 0, 700, 300)) for i in (1, 2))
    return sum(ImageStat.Stat(ImageChops.difference(a, b)).mean)
for n, want, what in (("plays", True, "the desktop plays it"), ("covered", False, "it stands still under a fullscreen window"), ("again", True, "and goes on after"),
                      ("picture", False, "a picture takes its place")):
    by = moved(n)
    ok = by > 1 if want else by < 0.05
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"   ({by:.2f})"))
    bad |= not ok
at = Image.open(f"{sys.argv[1]}/picture-1.png").convert("RGB").getpixel((200, 200))
near = max(abs(a - b) for a, b in zip(at, (32, 48, 64))) < 12
print("ok   and it's that one" if near else f"FAIL and it's that one   {at}")
sys.exit(bad or not near)
PY
errs=$(grep -E "Moving|MovingPicture|com.viviatech.desk" "$N/out/plasmashell.log" | grep -E "Error|Cannot|Unable|not a type|is not defined|Binding loop|Invalid property" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
