#!/bin/bash
# Plasma's popup windows on an Atom Bar (plasmoids/com.viviatech.bar/contents/applet/CompactApplet.qml), in a nested Plasma: every widget
# of Atom's that has a compact form, an add-on's and three of KDE's. KDE makes a popup window for each at once, and each of them stops the
# shell when the colour scheme changes; on our bar there's none until one opens. Counted where they're made (a few lines of C before
# libPlasmaQuick, in the nested shell only). Then: Meta and a screen reader's press on Atom's widgets make none and leave nothing open, KDE's
# clock opens above the bar, closes and opens again in the same window, the volume and the tray in theirs, and each still has its tooltip's area, its name and its press.
#   tools/nested/test-bar-popups.sh [--stock] [OUT_DIR]      (copies the logs and the shots there)       exit 0 = all good
#   --stock: as it is with KDE's own wrapper instead, only the numbers (windows, how long a colour scheme stops the shell)
#   BARS=4: that many screens, each with such a bar, and only the numbers too
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
stock=""; [ "${1:-}" = "--stock" ] && { stock=1; shift; }
copy_to=${1:-}
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID="${ATOM_NESTED_ID:-barpopups}" STOCK=$stock BARS=${BARS:-1}     # (what it writes stays inside)
main=$("$here/main-palette.sh") || exit 2
export MAIN_PAL=$main
export T; T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cat > "$T/count.c" <<'C'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
static int made;
#define POPUP(name) void name(void *self) { ((void (*)(void *))dlsym(RTLD_NEXT, #name))(self); fprintf(stderr, "ATOM-TEST popup window %d made\n", ++made); }
POPUP(_ZN11PlasmaQuick11AppletPopupC1Ev)
POPUP(_ZN11PlasmaQuick11AppletPopupC2Ev)
C
gcc -shared -fPIC -o "$T/count.so" "$T/count.c" || exit 2
python3 - "$T/appletsrc" "$BARS" <<'PY'
import json, sys
atom = ["launcher", "button", "claudeusage", "geminiusage", "sysstats", "network", "storage", "quick", "status", "session", "clock"]
ws = [f"com.viviatech.{w}" for w in atom] + ["com.example.atom.bar", "org.kde.plasma.digitalclock", "org.kde.plasma.volume", "com.atom.test.islanda"]
out = []
for c in range(1, int(sys.argv[2]) + 1):
    ids = [100 * c + i for i in range(len(ws))]
    layout = {"version": 1, "zones": {"start": [{"id": f"i{i}", "items": [i], "props": {}} for i in ids], "center": [], "end": []}, "stash": []}
    out += [f"[Containments][{c}]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen={c - 1}\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n"]
    out += [f"[Containments][{c}][Applets][{i}]\nimmutability=1\nplugin={w}\n" for i, w in zip(ids, ws)]
    out += [f"[Containments][{c}][General]\nAppletOrder={';'.join(map(str, ids))}\nLayout={json.dumps(layout, separators=(',', ':'))}\nStyle=islands\n",
            f"[Containments][{c + 40}]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen={c - 1}\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n"]
open(sys.argv[1], "w").write("\n".join(out))
PY
cat > "$T/tell.py" <<'PY'
"""In the nested session.  stall SCHEME: how long the shell doesn't answer while the colour scheme changes (ms, the longest wait and all over 50 ms).
press TEXT: a screen reader's press on every widget of the bar (its wrapper: "expandApplet" by its description), but KDE's."""
import subprocess, sys, time
if sys.argv[1] == "stall":
    import dbus
    shell = dbus.Interface(dbus.SessionBus().get_object("org.kde.plasmashell", "/PlasmaShell"), "org.kde.PlasmaShell")
    shell.evaluateScript("1")
    p = subprocess.Popen(["plasma-apply-colorscheme", sys.argv[2]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    waits, end = [], time.monotonic() + 4
    while time.monotonic() < end:
        t = time.monotonic(); shell.evaluateScript("1", timeout=60); waits.append((time.monotonic() - t) * 1000); time.sleep(0.004)
    p.wait()
    print(f"stall {sys.argv[2]} longest {max(waits):.0f} over50 {sum(w for w in waits if w > 50):.0f}")
else:
    import gi
    gi.require_version("Atspi", "2.0")
    from gi.repository import Atspi, GLib
    def walk(n):
        yield n
        for i in range(n.get_child_count()):
            c = n.get_child_at_index(i)
            if c: yield from walk(c)
    desk = Atspi.get_desktop(0)
    app = next(a for a in (desk.get_child_at_index(i) for i in range(desk.get_child_count())) if (a.get_name() or "").lower().startswith("plasma"))
    seen = []
    for n in walk(app):
        try:
            if n.get_role_name() in ("push button", "button") and (n.get_description() or "").startswith("Open ") and n.get_action_iface():
                seen.append(n)
        except GLib.Error:
            pass
    for n in seen:
        kde = any(k in n.get_name() + n.get_description() for k in sys.argv[2:])
        a = n.get_action_iface()
        names = [a.get_action_name(i) for i in range(a.get_n_actions())]
        press = next((i for i, x in enumerate(names) if "press" in x.lower()), None)
        ok = None if kde or press is None else a.do_action(press)
        print(f"wrapper {n.get_name()!r} ({n.get_description()!r}) {names} {'left alone' if kde else ok}")
        time.sleep(0.4)
PY
cat > "$T/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
A="$N/out/app.log"
mkdir -p "$HOME/.local/state/rice"; cp "$MAIN_PAL" "$HOME/.local/state/rice/palette-Virtual-0.json"
for i in $(seq "$BARS"); do printf '[PlasmaViews][Panel %s]\nfloating=0\n\n[PlasmaViews][Panel %s][Defaults]\nthickness=52\n\n' $i $i; done > "$N/config/plasmashellrc"
# (Atom's Plasma theme, where there's one: the frames are worked out from it)
theme="$HOME/.local/share/plasma/desktoptheme/Rice"
[ -d "$theme" ] && mkdir -p "$N/data/plasma/desktoptheme" && ln -sfn "$theme" "$N/data/plasma/desktoptheme/Rice" && printf '[Theme]\nname=Rice\n' > "$N/config/plasmarc"
ln -sfn "$REPO/docs/examples/bar/plasmoid" "$N/data/plasma/plasmoids/com.example.atom.bar"
if [ -n "$STOCK" ]; then
    rm "$N/data/plasma/plasmoids/com.viviatech.bar"
    cp -rL "$REPO/plasmoids/com.viviatech.bar" "$N/data/plasma/plasmoids/com.viviatech.bar"
    rm -r "$N/data/plasma/plasmoids/com.viviatech.bar/contents/applet"
fi
mkdir -p -m 700 "$N/a11y"
ATSPI_DBUS_IMPLEMENTATION=dbus-daemon XDG_RUNTIME_DIR="$N/a11y" /usr/lib/at-spi-bus-launcher --launch-immediately > "$N/out/a11y.log" 2>&1 & bus=$!
export QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1
sleep 0.5
LD_PRELOAD="$T/count.so" start_plasma 14
kw() { python3 -c "import sys; sys.path.insert(0, sys.argv[2]); from atom import kwinscript; print(kwinscript.run(sys.argv[1], answer=True))" "$1" "$REPO"; }
# the popups KWin shows, and where
popups() { kw 'answer(JSON.stringify(workspace.stackingOrder.filter(w => String(w.resourceClass).includes("plasmashell") && w.appletPopup).map(w => [Math.round(w.x), Math.round(w.y), Math.round(w.width), Math.round(w.height)])))' | sed "s/^/POPUPS $1 /" >> "$A"; }
# the middle of a widget on the bar ("end": its last button)
at() { python3 - "$L" "$@" <<'P'
import json, re, sys
b = [json.loads(x) for x in re.findall(r"ATOM bar 1 (\{.*\})", open(sys.argv[1], errors="replace").read())][-1]
i = next(x for l in b["islands"] for x in l["items"] if x[1] == sys.argv[2])
print(round(b["origin"][0] + i[2] + (i[4] / 2 if len(sys.argv) < 4 else i[4] - 12)), round(b["origin"][1] + i[3] + i[5] / 2))
P
}
$F move 800 300 wait 300
mark "rest"; shot rest; popups rest
for s in BreezeDark BreezeLight BreezeDark; do python3 "$T/tell.py" stall $s >> "$A" 2>&1; done
if [ -z "$STOCK" ] && [ "$BARS" = 1 ]; then
    mark "clock"; $F move $(at org.kde.plasma.digitalclock) wait 500 click wait 1500; popups clock; shot clock
    mark "clock closed"; $F move $(at org.kde.plasma.digitalclock) wait 300 click wait 1200; popups closed
    mark "clock again"; $F move 800 300 wait 300 move $(at org.kde.plasma.digitalclock) wait 300 click wait 1200; popups again
    $F key 1 wait 900; popups escaped
    mark "volume"; $F move $(at org.kde.plasma.volume) wait 300 click wait 1500; popups volume; shot volume
    $F key 1 wait 900
    # (the tray, last: KDE's makes a window of its own for itself, whatever wraps it)
    mark "tray"; qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript 'panelById(1).addWidget("org.kde.plasma.systemtray")' >/dev/null; sleep 3
    $F move $(at org.kde.plasma.systemtray end) wait 300 click wait 1500; popups tray; shot tray; $F key 1 wait 900
    # the popups that were opened know the colours too
    mark "after"; python3 "$T/tell.py" stall BreezeLight >> "$A" 2>&1; $F move $(at org.kde.plasma.digitalclock) wait 300 click wait 1500; shot clock-light
    mark "meta"; menu() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.activateLauncherMenu; sleep 2; }
    menu; popups meta; menu
    mark "press"; timeout 40 python3 "$T/tell.py" press Volume "Digital Clock" Panel >> "$A" 2>&1; sleep 1; popups press; shot press
fi
mark "end"; stop_plasma; kill $bus
I
chmod +x "$T/inner.sh"
N=$(ATOM_NESTED_OUTPUTS=$BARS ATOM_NESTED_W=1920 ATOM_NESTED_H=1080 "$here/run.sh" --plasma "$T/appletsrc" "$T/inner.sh" 180 | tail -1)
[ -n "$copy_to" ] && mkdir -p "$copy_to" && cp -r "$N/out/." "$copy_to/"
python3 - "$N/out" "$stock" "$BARS" <<'PY'
import json, re, sys
from pathlib import Path
N, stock = Path(sys.argv[1]), sys.argv[2]
log, app = ((N / f).read_text(errors="replace") if (N / f).exists() else "" for f in ("plasmashell.log", "app.log"))
def made(upto):         # windows made before a mark (None: it never got there)
    return log.split(f"ATOM ## {upto} ")[0].count("ATOM-TEST popup window") if f"ATOM ## {upto} " in log else None
print("popup windows made at rest:", made("rest"))
print("\n".join(re.findall(r"^stall .*", app, re.M)))
if stock or sys.argv[3] != "1":
    sys.exit(0 if made("rest") is not None and bool(made("rest")) == bool(stock) else 1)
fail = 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + (("   " + str(info)[:900]) if not ok else ""))
    fail |= not ok
at = lambda s: json.loads((re.findall(rf"^POPUPS {s} (\[.*\])", app, re.M) or ["null"])[-1])
bars = [json.loads(x) for x in re.findall(r"ATOM bar 1 (\{.*\})", log.split("ATOM ## rest ")[0])]
long = {i[1]: i[4] for l in bars[-1]["islands"] for i in l["items"]} if bars else {}
check("every widget is on the bar", len(long) >= 15 and sum(v > 0 for v in long.values()) >= 13, long)
check("no popup window at rest", made("rest") == 0, made("rest"))
check("none more for Meta on the launcher", made("press") == made("meta") and at("meta") == [] and 'shell kind "launcher"' in log, (made("meta"), made("press"), at("meta")))
pressed = re.findall(r"^wrapper .* True$", app, re.M)
check("a screen reader finds Atom's widgets by name and presses them", len(pressed) >= 8, re.findall(r"^wrapper .*|.*Error.*", app, re.M))
check("...and gets no empty popup", made("end") == made("press") and at("press") == [], (made("press"), made("end"), at("press")))
one = at("clock") or []
check("KDE's clock opens above the bar", len(one) == 1 and one[0][2] > 200 and one[0][3] > 200 and one[0][1] + one[0][3] <= 1080 - 40, one)
check("...in a window of its own, only now", made("clock closed") == 1, made("clock closed"))
check("...closes", at("closed") == [], at("closed"))
check("...and opens again, the same one in the same place", at("again") == one and made("volume") == 1, (at("again"), made("volume")))
check("...and Escape closes it", at("escaped") == [], at("escaped"))
check("the volume opens", len(at("volume") or []) == 1, at("volume"))
check("the tray opens", len(at("tray") or []) == 1, at("tray"))
bad = sorted({x for x in log.splitlines() if re.search(r"(com\.viviatech|CompactApplet).*(Error|undefined|not a |Unable|loop|Cannot|Invalid)", x)})
check("no errors in the log", not bad, bad[:8])
sys.exit(fail)
PY
rc=$?
echo "logs: $N/out"
exit $rc
