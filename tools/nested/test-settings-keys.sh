#!/bin/bash
# The arrow keys on a page of KDE's (nested KWin, a throwaway home; the page: Screen Locking): they walk from control to
# control and change nothing on the way, Enter switches and opens a list, and only what was chosen is saved.
# ATOM_SETTINGS_BIN: another build than ~/.local/bin's. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
export ATOM_SETTINGS_BIN=${ATOM_SETTINGS_BIN:-$HOME/.local/bin/atom-settings}
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
$F move 3 3 wait 100
"$ATOM_SETTINGS_BIN" --width 1500 --height 860 kcm_screenlocker > "$N/out/settings.log" 2>&1 & app=$!
sleep 4; shot start                                     # on the list "Lock screen automatically"
$F key 108 wait 300 key 28 wait 300; shot switched      # down: "Lock after waking from sleep", off
$F key 108 wait 300 key 28 wait 600; shot list          # down: the password's delay, its list open
$F key 108 wait 200 key 28 wait 600                     # the next one
$F key 103 wait 300 key 103 wait 300; shot back         # up again, to the first
$F keydown 29 key 31 keyup 29 wait 1500; shot saved
cp "$N/config/kscreenlockerrc" "$N/out/"
kill $app
I
chmod +x "$t/inner.sh"
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID=${ATOM_NESTED_ID:-keys}
out="$("$here/run.sh" "$t/inner.sh" 60 | tail -1)/out"
rm -rf "$t"
diff - "$out/kscreenlockerrc" <<W && echo "ok: the arrows only move ($out)"
[Daemon]
LockGrace=30
LockOnResume=false
W
