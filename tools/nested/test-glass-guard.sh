#!/bin/bash
# The live glass can't lock you out of the desktop: pkg/atom-glass/try.sh turns down a build that takes KWin down, and
# one that got in all the same stays off after three starts in a row that never ended (pkg/atom-glass/src/guard.h).
# Headless KWins of its own, one after the other; nothing of the session's or the user's is touched.
#
#   tools/nested/test-glass-guard.sh
#
# The good build is pkg/atom-glass/build's (./build.sh there, or cmake --build); a crashing one is built here, once.
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
good="$repo/pkg/atom-glass/build/atom_glass.so"
[ -f "$good" ] || { echo "no $good: build pkg/atom-glass first"; exit 2; }
t=$(mktemp -d "${XDG_CACHE_HOME:-$HOME/.cache}/atom-glass-guard.XXXXXX")
trap 'rm -rf "$t"' EXIT
fail=0
ok() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: $2, not $3"; fail=1; fi; }

cmake -S "$repo/pkg/atom-glass" -B "$t/build" -G Ninja -Wno-dev -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_CXX_FLAGS=-DATOM_GLASS_CRASH >/dev/null 2>&1 && cmake --build "$t/build" >/dev/null || { echo "the crashing build didn't build"; exit 2; }
bad="$t/build/atom_glass.so"

"$repo/pkg/atom-glass/try.sh" "$good" >/dev/null 2>&1; ok "a good build passes its trial" $? 0
"$repo/pkg/atom-glass/try.sh" "$bad" >/dev/null 2>&1;  ok "one that crashes KWin doesn't" $? 1

# as KWin finds it, with one file of notes over all the runs
mkdir -p "$t/plugins/kwin/effects/plugins"
so="$t/plugins/kwin/effects/plugins/atom_glass.so"
export ATOM_NESTED_PLUGINS="$t/plugins" ATOM_GLASS_GUARD="$t/guard.json" KDE_DEBUG=1
cat > "$t/inner.sh" <<'I'
#!/bin/bash
sleep 1
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass > "$ATOM_NESTED/out/loaded" 2>/dev/null
[ -z "${KILL_KWIN:-}" ] || kill -9 "$(qdbus6 org.freedesktop.DBus / org.freedesktop.DBus.GetConnectionUnixProcessID org.kde.KWin)"
I
chmod +x "$t/inner.sh"
start() { local n; n=$("$here/run.sh" "$t/inner.sh" 30 | tail -1); cat "$n/out/loaded" 2>/dev/null || true; }
notes() { python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); print(len(d["starts"]), "off" if d["off"] else "on")' "$ATOM_GLASS_GUARD"; }

cp "$bad" "$so"
for i in 1 2 3; do ok "start $i with the crashing build: KWin goes down" "$(start)" ""; done
ok "it's noted each time" "$(notes)" "3 on"
ok "start 4: KWin comes up without it" "$(start)" false
ok "and it's kept off" "$(notes)" "3 off"
ok "the next login too" "$(start)" false
sleep 1; cp "$good" "$so.new"; mv "$so.new" "$so"
ok "another build gets its chance" "$(start)" true
ok "a clean end leaves nothing noted" "$(notes)" "0 on"
KILL_KWIN=1 start >/dev/null
ok "a KWin that was killed counts once" "$(notes)" "1 on"
ok "and doesn't keep it off" "$(start)" true

# a system update brought another KWin: it refuses the old build; the one made for it is taken in without a new login
# (atom/builds.py), while KWin runs
sed 's/EffectPluginFactory[0-9]/EffectPluginFactory0/' "$good" > "$so.new"; mv "$so.new" "$so"
cat > "$t/inner.sh" <<I
#!/bin/bash
sleep 1
ask() { qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.\$1 atom_glass; }
before=\$(ask isEffectLoaded)
cp "$good" "$so.new"; mv "$so.new" "$so"
ask loadEffect > /dev/null
echo "\$before \$(ask isEffectLoaded)" > "\$ATOM_NESTED/out/loaded"
I
ok "a build for another KWin is refused, and its replacement loads" "$(start)" "false true"
exit $fail
