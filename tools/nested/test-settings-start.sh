#!/bin/bash
# What Atom Settings opens on (nested KWin, a throwaway home, a system bus of its own with stand-in radios: radios.py): the
# highlight is on Wi-Fi, its switch turns the Wi-Fi off and on without leaving, a card opens its page and Esc comes back to
# that card, typing searches, and the pages opened last are there the next time.
#   tools/nested/test-settings-start.sh [OUTDIR]     ATOM_SETTINGS_BIN: another build than ~/.local/bin's. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
out=${1:+$(realpath -m "$1")}
t=$(mktemp -d)
b="${XDG_RUNTIME_DIR:-/tmp}/atom-nested-start-$$"; mkdir -p "$b"
trap 'rm -rf "${t:?}" "${b:?}"' EXIT
export ATOM_SETTINGS_BIN=${ATOM_SETTINGS_BIN:-$HOME/.local/bin/atom-settings}
cat > "$t/bus.conf" <<'C'
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
C
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
case "${DBUS_SYSTEM_BUS_ADDRESS:-}" in *atom-nested-start*) ;; *) echo "not on the test's own system bus" >&2; exit 2;; esac
dbus-daemon --config-file="$BUSCONF" --address="$DBUS_SYSTEM_BUS_ADDRESS" --nofork > "$N/out/bus.log" 2>&1 & bus=$!
sleep 0.4
python3 "$REPO/tools/nested/radios.py" >> "$N/out/radios.log" 2>&1 & radios=$!
sleep 0.8
RIGHT=106; LEFT=105; DOWN=108; UP=103; ENTER=28; ESC=1
key() { local k; for k in "$@"; do $F key $k wait 320; done; }
step() { echo "## $1" | tee -a "$N/out/radios.log" >> "$N/out/settings.log"; }
$F move 3 3 wait 100
go() { "$ATOM_SETTINGS_BIN" --width 1500 --height 860 >> "$N/out/settings.log" 2>&1 & app=$!; sleep 3.5; }
go; shot start
step "off"; key $RIGHT; shot switch; key $ENTER; $F wait 900; shot off
step "on";  key $ENTER; $F wait 1200
key $LEFT; shot card
step "page"; key $RIGHT $RIGHT; shot next; key $DOWN; shot below; key $UP $ENTER; $F wait 1500; shot page
key $ESC $ESC; $F wait 700; shot back; key $RIGHT; step "bluetooth"; key $ENTER; $F wait 900; shot btoff; key $ENTER; $F wait 900
step "typed"; $F type "mouse" wait 900; shot typed; key $ENTER; $F wait 1500; shot found
step "again"
kill $app; sleep 0.5
cp "$XDG_STATE_HOME/atom-settings/recent.json" "$N/out/" 2>/dev/null
go; shot again
kill $app $radios $bus
I
chmod +x "$t/inner.sh"
N=$(DBUS_SYSTEM_BUS_ADDRESS="unix:path=$b/bus" BUSCONF="$t/bus.conf" ATOM_NESTED_ID="${ATOM_NESTED_ID:-start}" "$here/run.sh" "$t/inner.sh" 60 | tail -1)
[ -n "$out" ] && mkdir -p "$out" && cp -r "$N"/out/. "$out/"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
part() { sed -n "/^## $1\$/,/^## /p" "$N/out/radios.log"; }
check "the switch on its card turns the Wi-Fi off" 'part off | grep -q "set WirelessEnabled 0"'
check "and on again, without leaving" 'part on | grep -q "set WirelessEnabled 1"'
check "Esc comes back to the card the page was opened with" 'part bluetooth | grep -q "set .*Powered 0"'
check "the pages opened are kept, the newest first" 'grep -Eq "^\[\"kcm_mouse\"," "$N/out/recent.json"'
check "no errors in its log" '! grep -E "AtomSettings/(StartView|Radios|Main|Rail|TopBar|HomeView)" "$N/out/settings.log" | grep -E "Error|Cannot|Unable|not defined|Binding loop|not a type"'
cat "$N/out/recent.json" 2>/dev/null; echo
exit $fail
