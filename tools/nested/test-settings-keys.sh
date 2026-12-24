#!/bin/bash
# The arrow keys on a page of KDE's (nested KWin, a throwaway home; the page: Screen Locking): they walk from control to
# control and change nothing on the way, Enter switches and opens a list, and only what was chosen is saved. Then the rows
# of KDE's lists, which only a pointer reaches in KDE's own (Window scripts; Background services, longer than the window).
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
kill $app; wait $app 2>/dev/null
for page in kcm_kwin_scripts kcm_kded; do
    "$ATOM_SETTINGS_BIN" --width 1500 --height 860 $page > "$N/out/$page.log" 2>&1 & app=$!
    sleep 4; shot $page
    if [ $page = kcm_kded ]; then for i in $(seq 13); do $F key 108 wait 130; done; else $F key 108 wait 300; fi
    shot $page-down
    $F key 28 wait 500; shot $page-enter
    $F keydown 29 key 31 keyup 29 wait 1500; shot $page-saved
    kill $app; wait $app 2>/dev/null
done
cp "$N/config/kwinrc" "$N/config/kded5rc" "$N/out/" 2>/dev/null
I
chmod +x "$t/inner.sh"
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID=${ATOM_NESTED_ID:-keys}
out="$("$here/run.sh" "$t/inner.sh" 90 | tail -1)/out"
rm -rf "$t"
bad=0
row() { [ "$2" = "$3" ] && echo "ok: $1" || { echo "BAD: $1: $2"; bad=1; }; }
row "a row of a list switches with Enter, and only that one" "$(grep 'Enabled=' "$out/kwinrc")" "desktopchangeosdEnabled=true"
# (the time zone's is off to begin with)
row "the arrows walk down a list longer than its window" "$(grep -B1 'autoload=false' "$out/kded5rc" | grep Module | grep -vc geotimezoned)" 1
diff - "$out/kscreenlockerrc" <<W && echo "ok: the arrows only move ($out)" || bad=1
[Daemon]
LockGrace=30
LockOnResume=false
W
exit $bad
