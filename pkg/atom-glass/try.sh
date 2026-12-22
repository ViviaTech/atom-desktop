#!/bin/sh
# Try an atom_glass.so in a KWin of its own before the desktop gets it: headless, on a private bus, with a scratch
# home and nothing of the session's. build.sh runs it.
#   pkg/atom-glass/try.sh <atom_glass.so>
# Exit 1: KWin goes down with it (and not without it). 0: it ran, or it couldn't be tried here (no KWin, no GPU, a
# container...), which it says.
set -u
so=$(realpath "$1")
command -v kwin_wayland >/dev/null && command -v dbus-run-session >/dev/null && command -v qdbus6 >/dev/null \
    && [ -f /usr/share/dbus-1/session.conf ] || { echo "not tried: no KWin to try it in"; exit 0; }
t=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/atom-glass-try.XXXXXX")
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/with/kwin/effects/plugins" "$t/without" "$t/config" "$t/data" "$t/cache" "$t/state"
ln -s "$so" "$t/with/kwin/effects/plugins/atom_glass.so"
sed '/standard_session_servicedirs/d; /<include/d' /usr/share/dbus-1/session.conf > "$t/session.conf"
cat > "$t/ask.sh" <<'ASK'
#!/bin/sh
# (KWin runs this once it's up, and quits when it ends)
for i in 1 2 3 4 5 6 7 8 9 10; do
    r=$(qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass 2>/dev/null) && break
    sleep 0.2
done
sleep 1     # (a few frames)
qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.isEffectLoaded atom_glass >/dev/null 2>&1 && echo "$r" > "$ATOM_TRY"
ASK
chmod +x "$t/ask.sh"

# run <plugin folder>: a KWin with it; the answer ("true": it ran the effect to the end) in $said, "" when KWin died
run() {
    rm -f "$t/said"
    env -u DISPLAY -u WAYLAND_DISPLAY -u XAUTHORITY KDE_DEBUG=1 QT_PLUGIN_PATH="$1" ATOM_TRY="$t/said" \
        ATOM_GLASS_GUARD="$t/state/guard.json" ATOM_WINDOW_MATERIALS="$t/state/none.json" \
        XDG_CONFIG_HOME="$t/config" XDG_DATA_HOME="$t/data" XDG_CACHE_HOME="$t/cache" XDG_STATE_HOME="$t/state" \
        timeout -k 5 40 dbus-run-session --config-file="$t/session.conf" -- \
        kwin_wayland --virtual --no-lockscreen --no-global-shortcuts --socket "atom-glass-try-$$" \
        --width 640 --height 360 --exit-with-session "$t/ask.sh" > "$t/kwin.log" 2>&1
    said=$(cat "$t/said" 2>/dev/null)
}

run "$t/with"
if [ "$said" = true ]; then
    echo "tried: KWin runs it"
elif [ "$said" = false ]; then
    echo "tried: KWin runs, without it (no OpenGL here, or not made for this KWin)"
else
    log=$(tail -n 15 "$t/kwin.log")
    run "$t/without"
    if [ -n "$said" ]; then
        echo "KWin goes down with it. Its last words:" >&2
        echo "$log" >&2
        exit 1
    fi
    echo "not tried: KWin doesn't start here on its own"
fi
