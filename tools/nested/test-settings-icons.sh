#!/bin/bash
# KDE's Icons page in Atom Settings (nested KWin, a throwaway home): the arrows walk the gallery, Enter picks a card, and
# Apply keeps the pick in Atom's settings too, so the next look (atom/icons.py) doesn't put the old theme back.
# ATOM_SETTINGS_BIN: another build than ~/.local/bin's. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
export ATOM_SETTINGS_BIN=${ATOM_SETTINGS_BIN:-$HOME/.local/bin/atom-settings}
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
export HOME="$N/home" ATOM_RICE_ROOT="$REPO"
C="$HOME/.config/atom-plasma/settings.json"
mkdir -p "$(dirname "$C")"
echo '{"version": 3, "icons": {"set": "breeze"}, "mine": 1}' > "$C"
kwriteconfig6 --file kdeglobals --group Icons --key Theme breeze
$F move 3 3 wait 100
"$ATOM_SETTINGS_BIN" --width 1500 --height 860 kcm_icons > "$N/out/settings.log" 2>&1 & app=$!
sleep 4; shot start
$F key 106 wait 400 key 28 wait 500; shot picked
$F keydown 29 key 31 keyup 29 wait 2500; shot applied
cp "$C" "$N/out/settings.json"
kreadconfig6 --file kdeglobals --group Icons --key Theme > "$N/out/theme"
kill $app
I
chmod +x "$t/inner.sh"
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID=${ATOM_NESTED_ID:-icons}
out="$("$here/run.sh" "$t/inner.sh" 60 | tail -1)/out"
rm -rf "$t"
python3 - "$out" <<'P'
import json, sys
from pathlib import Path
out = Path(sys.argv[1])
theme, cfg = (out / "theme").read_text().strip(), json.loads((out / "settings.json").read_text())
ok = theme not in ("", "breeze") and cfg == {"version": 3, "icons": {"set": theme}, "mine": 1}
print("ok:" if ok else "FAIL:", theme, cfg, f"({out})")
sys.exit(not ok)
P
