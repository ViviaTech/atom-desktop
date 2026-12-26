#!/bin/bash
# A nested, isolated Plasma for testing the shell without touching the user's session.
#
#   tools/nested/run.sh [--plasma APPLETSRC] INNER.sh [SECONDS]
#
# KWin runs on a virtual 1600x900 output (ATOM_NESTED_W/H: another size; ATOM_NESTED_OUTPUTS=2: two of them side by side; ATOM_NESTED_SCALE=1.15: at a
# fractional scale, set once the inner script sources env.sh, for anything that must stay pixel-exact; socket
# "atom-spike-ID", one per checkout so worktrees can test side by side) inside its own D-Bus session with service
# activation OFF (an activating bus spawns a second xdg-document-portal that kills the user's). Config,
# data, cache and state live in a scratch dir, so nothing of the user's is read or written except what
# Plasma reads from $HOME (the Desktop folder, the wallpaper). With --plasma, the inner script can start
# plasmashell on that applets layout (start_plasma). A checkout that isn't the installed copy stands in its place
# (~/.config/plasma-rice) inside, so what the widgets run by that path (rice.py page, bin/...) is its own (with bwrap;
# ATOM_NESTED_LIVE=1: the installed one's). ATOM_NESTED_QML=DIR puts DIR first on the QML import path
# (an Atom.Native built with ATOM_QML_DEST=DIR, tried before it's installed). ATOM_NESTED_PLUGINS=DIR puts DIR
# first on the nested KWin's plugin path (pkg/atom-glass's effect from its build tree: DIR/kwin/effects/plugins).
# ATOM_NESTED_LOCK=1: with KWin's screen locker, on its own: no system bus (KDE's locker tells logind that the session is
# locked, and it would tell the user's), and a password of the test's: PAM's "kde" service is a stand-in in there that
# takes only $ATOM_NESTED_LOCK_PASSWORD ("test"), so nothing tried counts against the user's account. What's written under
# ~/.cache/rice, ~/.local/state/rice and ~/.config/atom-plasma stays inside too, and KDE's own files of this account are read-only. ATOM_NESTED_PERMS=1: KWin checks
# who may use its private protocols, as on a real login (no fakein then). ATOM_NESTED_ID: another session of the
# same checkout, side by side. ATOM_NESTED_KEYS=1: with KDE's global shortcuts, a set of its own (FILE: a kglobalshortcutsrc
# it starts from).
# The inner script gets:
#   N     scratch dir (logs and screenshots in $N/out)
#   F     fakein: pointer and keys for the nested KWin only (it refuses any other compositor)
#   L     plasmashell's log
#   start_plasma / stop_plasma (by PID: never pkill here, a name also matches the user's processes),
#   mark TEXT (a timestamped line in $L), shot NAME (screenshot to $N/out/NAME.png)
unset LD_LIBRARY_PATH           # (a terminal inside an AppImage hands its own old libraries down: notify-send dies on them)
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
applets=""
if [ "${1:-}" = "--plasma" ]; then applets=$(realpath "$2"); shift 2; fi
inner=$(realpath "$1"); secs=${2:-90}

# one nested session per checkout (git worktrees test side by side): its own scratch dir and socket
id=$(printf %s "$repo" | cksum | cut -d' ' -f1)${ATOM_NESTED_ID:+-$ATOM_NESTED_ID}
N=${ATOM_NESTED_DIR:-${XDG_RUNTIME_DIR:-/tmp}/atom-nested-$id}
rm -rf "$N"; mkdir -p "$N"/{config,data/plasma/plasmoids,cache,state,out,bin}
sed '/standard_session_servicedirs/d; /<include/d' /usr/share/dbus-1/session.conf > "$N/session.conf"

# fakein, built once per source change
fake=${XDG_CACHE_HOME:-$HOME/.cache}/rice/nested
mkdir -p "$fake"
if [ ! -x "$fake/fakein" ] || [ "$here/fakein.c" -nt "$fake/fakein" ] || [ "$here/fake-input.xml" -nt "$fake/fakein" ]; then
    wayland-scanner client-header "$here/fake-input.xml" "$fake/fake-input.h"
    wayland-scanner private-code "$here/fake-input.xml" "$fake/fake-input.c"
    gcc -O1 -I"$fake" -o "$fake/fakein.$$" "$here/fakein.c" "$fake/fake-input.c" $(pkg-config --cflags --libs wayland-client)
    mv -f "$fake/fakein.$$" "$fake/fakein"     # whole, even when two checkouts build it at once
fi

# the rice's core widgets, optional module widgets, and test widgets, by link
for p in "$repo"/plasmoids/* "$here"/plasmoids/*; do [ -d "$p" ] && ln -sfn "$p" "$N/data/plasma/plasmoids/$(basename "$p")"; done
for m in "$repo"/modules/*/plasmoid; do
    [ -f "$m/metadata.json" ] || continue
    pid=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["KPlugin"]["Id"])' "$m/metadata.json" 2>/dev/null || true)
    [ -n "$pid" ] && ln -sfn "$m" "$N/data/plasma/plasmoids/$pid"
done
mod_qml=""
for q in "$repo"/modules/*/qml; do [ -d "$q" ] && mod_qml="${mod_qml:+$mod_qml:}$q"; done
[ -n "$applets" ] && cp "$applets" "$N/config/plasma-org.kde.plasma.desktop-appletsrc"

cat > "$N/env.sh" <<EOF
export N="$N" F="$fake/fakein" L="$N/out/plasmashell.log" REPO="$repo"
export QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=wayland XDG_CURRENT_DESKTOP=KDE KDE_FULL_SESSION=true
export KDE_SESSION_VERSION=6 QML_XHR_ALLOW_FILE_READ=1
export ATOM_PAD_TEST_NAME="Atom test pad${ATOM_NESTED_ID:+ $ATOM_NESTED_ID}"      # (tools/nested/pad.py's, and the one bin/pad.py hears)
export QSG_ATLAS_WIDTH=512 QSG_ATLAS_HEIGHT=512          # as the live shell has it (atom/install.py)
export QML_IMPORT_PATH="${ATOM_NESTED_QML:+$ATOM_NESTED_QML:}$repo/qml${mod_qml:+:$mod_qml}:\$HOME/.local/lib/qt6/qml"
# by PID only: a name (pkill -x plasmashell) also matches the USER's processes outside the nested session
start_plasma() { /usr/lib/kactivitymanagerd & KAMD_PID=\$!; sleep 1; MALLOC_ARENA_MAX=2 ATOM_MALLOC=1 plasmashell --no-respawn >> "\$L" 2>&1 & PLASMA_PID=\$!; sleep "\${1:-7}"; }
stop_plasma() { kill \$PLASMA_PID \$KAMD_PID 2>/dev/null; sleep 1; }
pkill() { echo "nested tests: kill by PID (pkill would reach the user's session)" >&2; return 1; }
killall() { pkill; }
mark() { echo "qml: ATOM ## \$* \$(( \$(date +%s%3N) % 100000 ))" >> "\$L"; }
shot() { timeout 10 spectacle -b -n -f -o "\$N/out/\$1.png" >/dev/null 2>&1; }
# ATOM_NESTED_SCALE=1.15: the outputs at a fractional scale (KWin's own --scale only makes a virtual output bigger)
if [ -n "\${ATOM_NESTED_SCALE:-}" ]; then
    for o in \$(seq 0 \$(( \${ATOM_NESTED_OUTPUTS:-1} - 1 ))); do kscreen-doctor "output.Virtual-\$o.scale.\$ATOM_NESTED_SCALE" >/dev/null 2>&1; done
    sleep 1
fi
EOF
: > "$N/out/plasmashell.log"

unset DISPLAY XAUTHORITY
export ATOM_NESTED="$N"
[ -n "${ATOM_NESTED_PLUGINS:-}" ] && export QT_PLUGIN_PATH="$ATOM_NESTED_PLUGINS${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
installed="$HOME/.config/plasma-rice"
as=()
if [ -z "${ATOM_NESTED_LIVE:-}" ] && [ -d "$installed" ] && [ "$(realpath "$installed")" != "$(realpath "$repo")" ] && command -v bwrap >/dev/null; then
    as=(bwrap --dev-bind / / --bind "$repo" "$(realpath "$installed")" --die-with-parent)
fi
# (Atom Settings looks in ~/.local/lib before the import path: the built module stands there too)
native="$HOME/.local/lib/qt6/qml/Atom/Native"
[ ${#as[@]} -gt 0 ] && [ -d "${ATOM_NESTED_QML:-}/Atom/Native" ] && [ -d "$native" ] && as+=(--ro-bind "$(realpath "$ATOM_NESTED_QML/Atom/Native")" "$native")
lock=(--no-lockscreen)
if [ -n "${ATOM_NESTED_LOCK:-}" ]; then
    command -v bwrap >/dev/null || { echo "ATOM_NESTED_LOCK needs bwrap" >&2; exit 2; }
    lock=()
    printf '#!/bin/bash\nIFS= read -r -d "" p; echo "asked" >> "%s/out/pam.log"\n[ "$p" = "%s" ] && echo "right" >> "%s/out/pam.log"\n' \
        "$N" "${ATOM_NESTED_LOCK_PASSWORD:-test}" "$N" > "$N/bin/password"
    chmod +x "$N/bin/password"
    printf '#%%PAM-1.0\nauth required pam_exec.so quiet expose_authtok %s\naccount required pam_permit.so\n' "$N/bin/password" > "$N/pam-kde"
    printf '#%%PAM-1.0\nauth required pam_deny.so\naccount required pam_deny.so\n' > "$N/pam-none"
    [ ${#as[@]} -gt 0 ] || as=(bwrap --dev-bind / / --die-with-parent)
    as+=(--ro-bind "$N/pam-kde" /usr/lib/pam.d/kde --ro-bind "$N/pam-none" /usr/lib/pam.d/kde-fingerprint
         --ro-bind "$N/pam-none" /usr/lib/pam.d/kde-smartcard)
    case "${DBUS_SYSTEM_BUS_ADDRESS:-}" in *atom-nested-*) ;; *) as+=(--setenv DBUS_SYSTEM_BUS_ADDRESS "unix:path=$N/no-system-bus");; esac      # (or one of the test's own)
    for d in "$HOME/.cache/rice" "$HOME/.local/state/rice" "$HOME/.config/atom-plasma"; do
        [ -d "$d" ] && as+=(--overlay-src "$d" --tmp-overlay "$d")
    done
    # (what KDE keeps for this account can't be written at all: a test that changes any of it needs a home of its own, home.sh own_home)
    for f in kwinrc kdeglobals kcminputrc plasmarc plasmanotifyrc klipperrc knighttimerc ksplashrc plasmaparc kglobalshortcutsrc klassy/klassyrc; do
        [ -f "$HOME/.config/$f" ] && as+=(--ro-bind "$HOME/.config/$f" "$HOME/.config/$f")
    done
fi
keys=(--no-global-shortcuts)
[ -n "${ATOM_NESTED_KEYS:-}" ] && keys=()
[ -f "${ATOM_NESTED_KEYS:-}" ] && cp "$ATOM_NESTED_KEYS" "$N/config/kglobalshortcutsrc"
perms=(KWIN_WAYLAND_NO_PERMISSION_CHECKS=1)
[ -n "${ATOM_NESTED_PERMS:-}" ] && perms=()
timeout "$secs" "${as[@]}" dbus-run-session --config-file="$N/session.conf" -- \
  env XDG_CONFIG_HOME="$N/config" XDG_DATA_HOME="$N/data" XDG_CACHE_HOME="$N/cache" XDG_STATE_HOME="$N/state" \
      QT_FORCE_STDERR_LOGGING=1 "${perms[@]}" \
  kwin_wayland --virtual "${lock[@]}" "${keys[@]}" --socket "atom-spike-$id" \
      --width "${ATOM_NESTED_W:-1600}" --height "${ATOM_NESTED_H:-900}" --output-count "${ATOM_NESTED_OUTPUTS:-1}" --exit-with-session "$inner" > "$N/out/kwin.log" 2>&1 || true
rm -rf "${N:?}/cache"       # (shaders and icons, ~12 MB a session: the runtime folder is small, and the live desktop's too)
echo "$N"
