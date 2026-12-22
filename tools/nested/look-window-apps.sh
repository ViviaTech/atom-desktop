#!/bin/bash
# How the window materials look under REAL apps (Dolphin, and Zen where it's installed) in a nested KWin with this
# machine's looks: your app style and its opacities (kdeglobals, darklyrc), better-blur with its forced classes, the
# window corners and atom_glass from pkg/atom-glass/build. Behind them: a page of text and stripes, so blur, bend and
# readability show. test-window-material.sh checks the effect itself with a plain test window.
#
#   tools/nested/look-window-apps.sh [NAME...]      (default: off glass pane card clear; off = no underlay)
#
# Shots: $N/out/<app>-<name>.png. Exit 1 when a glass changes nothing under an app (compared with off).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
so="$repo/pkg/atom-glass/build/atom_glass.so"
[ -f "$so" ] || { echo "no $so: build pkg/atom-glass first" >&2; exit 2; }
names="${*:-off glass pane card clear}"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/plugins/kwin/effects/plugins" "$t/files/Pictures" "$t/files/Projects" "$t/zen"
ln -s "$so" "$t/plugins/kwin/effects/plugins/atom_glass.so"
for f in notes.md plan.txt photo.png song.ogg; do : > "$t/files/$f"; done
export ATOM_NESTED_PLUGINS="$t/plugins" ATOM_WINDOW_MATERIALS="$t/window-materials.json"
export ATOM_NESTED_W=1920 ATOM_NESTED_H=1200

cat > "$t/behind.qml" <<'Q'
import QtQuick
import QtQuick.Window
Window {
    visible: true; width: 1920; height: 1200; flags: Qt.FramelessWindowHint; title: "behind"; color: "#f4f1ea"
    Text {
        width: parent.width / 2; padding: 20; wrapMode: Text.Wrap; color: "#1b1b1b"; font.pixelSize: 19
        text: Array(60).fill("The quick brown fox jumps over the lazy dog, and the window over this page should stay readable.").join(" ")
    }
    Row {
        x: parent.width / 2; width: parent.width / 2; height: parent.height
        Repeater { model: 24; Rectangle { required property int index; width: 40; height: 1200; color: index % 2 ? "#ffe000" : "#0040ff" } }
    }
}
Q
cat > "$t/contract.py" <<'P'
import json, os, sys
path, out, name = sys.argv[1:]
o = {"material": "liquid", "mode": -1, "light": False, "opaque": False, "transparent": name == "clear", "veil": 0.0, "grain": 0.0,
     "picture": "", "surface_lowest": "#080618", "surface_high": "#222035", "primary": "#8269f8", "secondary": "#9f84f9",
     "tertiary": "#f72380"}
if name in ("glass", "pane", "card"):
    o["liquid"] = {"glass": name}
json.dump({"format": 1, "radius": 14, "exclude": [], "outputs": {out: o}}, open(path + ".tmp", "w"))
os.replace(path + ".tmp", path)
P
prof=$(ls -d "$HOME/.config/zen/"*release*/ 2>/dev/null | head -1 || true)
if [ -n "$prof" ]; then            # (its look only: the theme and the settings that load it, no sessions or logins)
    cp -r "$prof/chrome" "$t/zen/" 2>/dev/null || true
    grep -hE 'legacyUserProfile|transparen|backdrop|zen\.(theme|widget)|allow_transparent' "$prof/user.js" "$prof/prefs.js" > "$t/zen/user.js" 2>/dev/null || true
    echo 'user_pref("zen.welcome-screen.seen", true); user_pref("browser.aboutwelcome.enabled", false); user_pref("browser.shell.checkDefaultBrowser", false); user_pref("app.update.enabled", false); user_pref("datareporting.policy.dataSubmissionEnabled", false);' >> "$t/zen/user.js"
fi

cat > "$t/inner.sh" <<I
#!/bin/bash
source "\$ATOM_NESTED/env.sh"
out=\$(kscreen-doctor -o 2>/dev/null | sed -E 's/\x1b\[[0-9;]*m//g' | awk '/Output:/ {print \$3; exit}')
for f in kdeglobals darklyrc klassy breezerc; do cp -r "\$HOME/.config/\$f" "\$XDG_CONFIG_HOME/" 2>/dev/null; done
for f in color-schemes; do ln -sfn "\$HOME/.local/share/\$f" "\$XDG_DATA_HOME/\$f"; done
python3 - "\$HOME/.config/kwinrc" "\$XDG_CONFIG_HOME/kwinrc" <<'P'
import re, sys
live, here = (open(f).read() if __import__("os").path.exists(f) else "" for f in sys.argv[1:])
keep = [s for s in re.split(r"(?m)^(?=\[)", live) if re.match(r"\[(Effect-better-blur-dx|Round-Corners|org\.kde\.kdecoration2)\]", s)]
open(sys.argv[2], "w").write(here + "\n" + "".join(keep) + "\n[Plugins]\nbetter_blur_dxEnabled=true\nblurEnabled=false\nkwin4_effect_shapecorners_riceEnabled=true\n")
P
qdbus6 org.kde.KWin /KWin reconfigure; sleep 1
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect blur
for e in better_blur_dx kwin4_effect_shapecorners_rice; do qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect \$e; done
for e in atom_glass better_blur_dx kwin4_effect_shapecorners_rice blur; do echo "\$e \$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded \$e)" >> "\$N/out/probe.log"; done
qml6 "$t/behind.qml" >/dev/null 2>&1 & B=\$!
sleep 1.5
look() {
    for n in $names; do python3 "$t/contract.py" "\$ATOM_WINDOW_MATERIALS" "\$out" \$n; sleep 1; shot "\$1-\$n"; done
}
QT_STYLE_OVERRIDE= dolphin --new-window "$t/files" >> "\$N/out/dolphin.log" 2>&1 & D=\$!
sleep 5; look dolphin; kill \$D; sleep 1
if [ -n "$prof" ]; then
    MOZ_ENABLE_WAYLAND=1 MOZ_CRASHREPORTER_DISABLE=1 "\$HOME/.local/share/zen/zen" --no-remote --profile "$t/zen" >> "\$N/out/zen.log" 2>&1 & Z=\$!
    sleep 9; look zen; kill \$Z; sleep 2
fi
kill \$B
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" "$t/inner.sh" 120 | tail -1)
cat "$N/out/probe.log"
python3 - "$N/out" $names <<'PY'
import sys
from pathlib import Path
from PIL import Image, ImageChops
out, names, bad = Path(sys.argv[1]), sys.argv[2:], 0
PART = {"dolphin": (600, 400, 1320, 880), "zen": (330, 250, 495, 920)}     # (Zen: the sidebar; its page is opaque)
for app in ("dolphin", "zen"):
    if not (out / f"{app}-off.png").exists():
        continue
    off = Image.open(out / f"{app}-off.png").convert("RGB")
    for n in names:
        if n == "off":
            continue
        d = ImageChops.difference(off, Image.open(out / f"{app}-{n}.png").convert("RGB")).convert("L")
        d = d.crop(PART[app])
        share = sum(d.histogram()[7:]) / (d.width * d.height)
        ok = share > 0.1
        bad |= not ok
        print(("ok   " if ok else "FAIL ") + f"{app}: {n} changes {share:.0%} of its see-through part")
print("shots:", out)
sys.exit(bad)
PY
