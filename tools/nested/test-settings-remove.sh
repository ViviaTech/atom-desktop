#!/bin/bash
# Atom Settings asks before a KDE page removes something (nested KWin, a throwaway home; the page: Autostart, with three
# login scripts, one of them Atom's own). Enter where the page starts removes nothing; Enter, Space and a click on a cross
# ask first, with the highlight on "Keep it"; agreeing removes that one and no other.
# ATOM_SETTINGS_BIN: another build than ~/.local/bin's. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
export ATOM_SETTINGS_BIN=${ATOM_SETTINGS_BIN:-$HOME/.local/bin/atom-settings}
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
pal=$("$REPO/tools/nested/main-palette.sh" 2>/dev/null)
mkdir -p "$N/state/rice"; [ -n "$pal" ] && cp "$pal" "$N/state/rice/palette.json"
E="$N/config/plasma-workspace/env"; mkdir -p "$E"
printf '# Atom Desktop (X-AtomPlasma)\n' > "$E/atom-shims.sh"; printf '#!/bin/sh\n' > "$E/mine.sh"; printf '#!/bin/sh\n' > "$E/other.sh"
chmod +x "$E"/*
say() { echo "$1: $(ls "$E" | tr '\n' ' ')" >> "$N/out/files.txt"; }
"$ATOM_SETTINGS_BIN" --width 1500 --height 860 kcm_autostart > "$N/out/settings.log" 2>&1 & app=$!
sleep 4; shot start
$F key 28 wait 600; shot start-enter; say start                             # on the first one's row, which does nothing
$F key 106 wait 400; shot cross; $F key 28 wait 600; shot ask-atom; say asked
$F key 28 wait 600; say kept                                                # (Enter again: Keep it)
$F key 108 wait 300 key 57 wait 600; shot ask; say space
$F key 105 wait 300; shot ask-remove; $F key 28 wait 1500; shot removed; say removed
$F move 1467 389 wait 200 click wait 600; shot ask-click; say clicked       # other.sh's cross
$F key 1 wait 500; say closed
kill -0 $app 2>/dev/null && kill $app
I
chmod +x "$t/inner.sh"
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID=remove
out="$("$here/run.sh" "$t/inner.sh" 60 | tail -1)/out"
rm -rf "$t"
all="atom-shims.sh mine.sh other.sh "
diff - "$out/files.txt" <<W && ! grep -E "qml/AtomSettings/.*(Error|Unable)" "$out/settings.log" && echo "ok: nothing goes without being asked ($out)"
start: $all
asked: $all
kept: $all
space: $all
removed: atom-shims.sh other.sh 
clicked: atom-shims.sh other.sh 
closed: atom-shims.sh other.sh 
W
