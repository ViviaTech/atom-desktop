#!/bin/bash
# What the shell leaves alone, nested on two screens in a home of its own: with every screen dark (the topic "screens" on Atom's Bus, as
# bin/displayd.py says it) KDE's sensors fall silent, and go on as they wake; over a fullscreen game nothing of the app drawer's stays, not even
# its unseen strip, and over any other fullscreen window the strip is there; a screen that leaves is tidied up after. Exit 0 = all good.
#   tools/nested/test-rest.sh [OUT_DIR]        (copies the logs and the shot there)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID="${ATOM_NESTED_ID:-rest}" ATOM_NESTED_OUTPUTS=2        # (nothing real is written, and no system bus)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export WALLS="$t/walls"; mkdir -p "$WALLS"
python3 - "$t" <<'P'
import sys
from pathlib import Path
out, widgets = [], ["launcher", "glimpse", "geminiusage", "network", "sysstats", "clock"]
for bar, screen in ((1, 0), (20, 1)):
    ids = [bar * 10 + i for i in range(len(widgets))]
    out.append(f"[Containments][{bar}]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen={screen}\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n")
    out += [f"[Containments][{bar}][Applets][{i}]\nimmutability=1\nplugin=com.viviatech.{w}\n" for i, w in zip(ids, widgets)]
    zone = lambda name, its: '{"id":"%s","items":%s,"props":{}}' % (name, list(its))
    out.append(f"[Containments][{bar}][General]\nAppletOrder={';'.join(map(str, ids))}\nLayout=" + '{"version":1,"zones":{"start":[%s],"center":[],"end":[%s]},"stash":[]}\nStyle=islands\n'
               % (zone("go", ids[:2]), zone("meters", ids[2:5]) + "," + zone("time", ids[5:])))
    out.append(f"[Containments][{bar + 3}]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen={screen}\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n")
Path(sys.argv[1], "appletsrc").write_text("\n".join(out))
P
cat > "$t/app.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window { visible: true; title: "whole"; color: "#203040"; visibility: Window.FullScreen }
Q
cat > "$t/inner.sh" <<I
#!/bin/bash
APP="$t/app.qml"
I
cat >> "$t/inner.sh" <<'I'
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/home.sh"
own_home
now=$(date +%s)
mkdir -p "$HOME/.t3/caches" "$HOME/.cache/gemini" "$N/cache/gemini"
echo "{\"usageLimits\":{\"checkedAt\":$now,\"windows\":[{\"id\":\"gemini-5h\",\"usedPercent\":42,\"windowDurationMins\":300,\"resetsAt\":$((now + 9000))},{\"id\":\"gemini-weekly\",\"usedPercent\":20,\"windowDurationMins\":10080,\"resetsAt\":$((now + 90000))}]}}" > "$HOME/.t3/caches/antigravity.json"
echo "{\"event\":\"post\",\"tool\":\"x\",\"model\":\"\",\"ts\":$((now + 60))}" | tee "$HOME/.cache/gemini/activity.json" > "$N/cache/gemini/activity.json"
/usr/bin/ksystemstats >/dev/null 2>&1 & sensors=$!
sleep 1; start_plasma 7; listen
# how many messages in four seconds, and how often the fullest of them tells the processor's load
listens() { timeout 4 dbus-monitor --session "interface='org.kde.ksystemstats1'" 2>/dev/null | awk '/member=/ { m = /newSensorData/; n += m; c = 0 } m && /cpu\/all\/usage/ { if (++c > most) most = c } END { print n + 0, most + 0 }'; }
say() { echo "$*" >> "$N/out/said"; }
heard() { listens > "$N/out/heard"; read -r n most < "$N/out/heard"; say "$1" "$n"; say "$1-times" "$most"; }
heard on; shot bar
post screens '{"off": true}'; sleep 1.2; heard dark
post screens '{"off": false}'; sleep 0.5
bar() { post bar "{\"screen\":\"Virtual-$1\",\"covered\":[],\"cover\":[],\"pointer\":\"Virtual-$1\"}"; sleep 0.4; }        # (the islands go from screen to screen)
for i in 1 0 1 0; do bar $i; done
heard awake
strip() { python3 -B -c "import sys; sys.path.insert(0, sys.argv[1]); from atom import kwinscript; print(kwinscript.run(sys.argv[2], answer=True))" "$REPO" \
    "answer(workspace.windowList().filter(w => w.pid === $PLASMA_PID && !w.deleted && w.output.name === 'Virtual-0' && Math.min(w.width, w.height) <= 3).length)"; }
$F move 800 450
qml6 "$APP" >/dev/null 2>&1 & app=$!; sleep 2.5; say film "$(strip)"; kill $app; sleep 1.2
SteamAppId=730 qml6 "$APP" >/dev/null 2>&1 & app=$!; sleep 2.5; say game "$(strip)"; kill $app; sleep 1.2
say after "$(strip)"
kscreen-doctor output.Virtual-1.disable >/dev/null 2>&1; sleep 8.5
say tidied "$(grep -c 'ATOM tidied' "$L")"
kill -0 $PLASMA_PID 2>/dev/null && say alive 1
stop_plasma; kill $sensors
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 90 | tail -1)
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp -r "$N/out/." "$copy_to/"
python3 - "$N/out" <<'P'
import re
import sys
from pathlib import Path
out = Path(sys.argv[1])
said = {a: int(b or 0) for a, b in (x.split(" ", 1) for x in (out / "said").read_text().splitlines())}
log = (out / "plasmashell.log").read_text(errors="replace")
bad = 0
for ok, what in ((said.get("on", 0) > 3, "KDE's sensors tell the bars' meters"), (said.get("dark") == 0, "with the screens off they say nothing"),
                 (said.get("awake", 0) > 3, "and go on as they wake"),
                 (said.get("on-times") == 1 and said.get("awake-times") == 1, "each thing is told once, also after the islands went to and fro"), (said.get("film") == 1, "over a fullscreen window the drawer's strip waits at the edge"),
                 (said.get("game") == 0, "over a game nothing does"), (said.get("after") == 0, "nor once no window is fullscreen"),
                 (said.get("tidied") == 1, "a screen that left is tidied up after, once"), (said.get("alive") == 1, "the shell is still there")):
    print(("ok   " if ok else "FAIL ") + what + ("" if ok else f"   {said}"))
    bad += not ok
errors = sorted(set(re.findall(r"^.*(?:TypeError|ReferenceError|Binding loop|not a type|Cannot assign|graphics scene|Cyclic).*$", log, re.M)))
print("ok   no errors" if not errors else "FAIL errors: " + "\n".join(errors[:6]))
sys.exit(bad > 0 or bool(errors))
P
code=$?
echo "logs: $N/out"
exit $code
