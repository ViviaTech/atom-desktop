#!/bin/bash
# A new machine, start to end: `curl | sh` on Plasma as it comes, in a sandbox of its own (tools/nested/install/).
#
#   tools/nested/test-install.sh [STEP...]      (steps: tools/nested/install/inside.py; none = all of them)
#
# Nothing of yours can be reached from inside: bwrap shows it the system read-only, an empty home, no session bus, no
# display and no network. KWin runs there on a virtual screen. systemctl, pacman, makepkg and
# pkexec are stand-ins that write down what they're asked.
# ATOM_TEST_BUILDS=DIR keeps the compiled parts between runs (they take minutes), or takes them from there.
# ATOM_TEST_NO_GPU=1: without the graphics card, as on a build server (KWin draws with Mesa's llvmpipe through /dev/udmabuf).
# ATOM_TEST_HERE=1: no bwrap, for a container that is thrown away anyway (.github/workflows/install.yml), run as its root.
# Logs, screenshots and the home as it was left: the folder it names at the end.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d "${ATOM_NESTED_DIR:-${TMPDIR:-/tmp}}/atom-install-XXXXXX")
mkdir -p "$W"/{home,out,bin,run}
chmod 700 "$W/run"
python3 "$here/install/origin.py" "$W"
cp -r "$here/install/." "$W/bin/"
[ -z "${ATOM_TEST_TRY:-}" ] || cp "$ATOM_TEST_TRY" "$W/bin/try.py"
builds=${ATOM_TEST_BUILDS:-$W/builds}
mkdir -p "$builds"

env=(HOME=/home/atom USER=atom LOGNAME=atom SHELL=/bin/sh LANG=C.UTF-8 TERM=dumb PATH=/work/bin:/usr/bin
     XDG_RUNTIME_DIR=/work/run OUT=/work/out BUILDS=/builds XDG_CURRENT_DESKTOP=KDE XDG_SESSION_TYPE=wayland KDE_FULL_SESSION=true
     KDE_SESSION_VERSION=6 QT_QPA_PLATFORM=wayland QT_FORCE_STDERR_LOGGING=1 KWIN_WAYLAND_NO_PERMISSION_CHECKS=1
     ATOM_REPO=/work/origin.git)
session=(dbus-run-session -- kwin_wayland --virtual --no-lockscreen --socket atom-install --width 1920 --height 1080
         --exit-with-session "/work/bin/inside.py $*")
if [ -n "${ATOM_TEST_HERE:-}" ]; then
    # (the same paths as in the sandbox: the container's own; as somebody without root, who gets an account here)
    ln -sfn "$W" /work; ln -sfn "$builds" /builds; ln -sfn "$W/home" /home/atom
    id atom >/dev/null 2>&1 || useradd --no-create-home --shell /bin/sh atom
    chown -R atom: "$W" "$builds"
    env -i "${env[@]}" setpriv --reuid atom --regid atom --clear-groups "${session[@]}" > "$W/out/kwin.log" 2>&1 || true
else
    ro=()
    for d in /sys /var/lib/pacman /var/cache/fontconfig /opt; do [ -e "$d" ] && ro+=(--ro-bind "$d" "$d"); done
    gpu=/dev/dri
    [ -z "${ATOM_TEST_NO_GPU:-}" ] || gpu=/dev/udmabuf
    [ -e "$gpu" ] && ro+=(--dev-bind "$gpu" "$gpu")
    bwrap --unshare-all --die-with-parent --new-session --hostname atom-test \
        --dev /dev --ro-bind /usr /usr --ro-bind /etc /etc "${ro[@]}" \
        --symlink usr/bin /bin --symlink usr/bin /sbin --symlink usr/lib /lib --symlink usr/lib /lib64 \
        --proc /proc --tmpfs /tmp --tmpfs /run --tmpfs /home --bind "$W/home" /home/atom --bind "$W" /work --bind "$builds" /builds \
        --clearenv \
        env -i "${env[@]}" "${session[@]}" > "$W/out/kwin.log" 2>&1 || true
fi
cat "$W/out/result.txt" 2>/dev/null || { echo "it never got to run: $W/out/kwin.log"; exit 1; }
echo "$W"
grep -q '^all of it holds' "$W/out/result.txt"
