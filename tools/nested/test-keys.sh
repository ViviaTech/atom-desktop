#!/bin/bash
# "Atom's keys" in Atom Settings, in a nested Plasma with KDE's shortcut service of its own and a throwaway home: an
# application's key works without a new login, a row takes the keys pressed, one in use is asked for first, Esc cancels,
# Backspace takes it off, the reset and "Try it" do what they say.
#   tools/nested/test-keys.sh [OUT_DIR]     ATOM_SETTINGS_BIN, ATOM_NESTED_QML: other builds. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
out=${1:+$(realpath -m "$1")}
main=$("$here/main-palette.sh") || exit 2
export ATOM_SETTINGS_BIN=${ATOM_SETTINGS_BIN:-$HOME/.local/bin/atom-settings} MAIN_PALETTE=$main
t=$(mktemp -d)
trap 'rm -rf "${t:?}"' EXIT
applet() { printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' "$1" "$2"; }
{
printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n\n'
applet 2 com.viviatech.launcher
applet 3 com.atom.test.islanda
applet 4 com.viviatech.status
applet 5 com.viviatech.clock
printf '[Containments][1][General]\nAppletOrder=2;3;4;5\n\n'
printf '[Containments][20]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen=0\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n\n'
} > "$t/appletsrc"
printf '[services][net.local.rice-wall-next.desktop]\n_launch=Meta+Alt+N\n\n[services][net.local.rice-tiling.desktop]\n_launch=Meta+Alt+T\n\n[plasmashell]\nactivate widget 4=Meta+B,none,Activate Widget 4\n' > "$t/keys"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
H="$N/home"; mkdir -p "$XDG_DATA_HOME/applications" "$H/.local/share" "$H/.local/state/rice" "$H/.config/atom-plasma"
ln -s "$XDG_DATA_HOME/applications" "$H/.local/share/applications"
ln -s "$HOME/.local/share/fonts" "$H/.local/share/fonts"
ln -s "$XDG_CONFIG_HOME/kglobalshortcutsrc" "$H/.config/kglobalshortcutsrc"
cp "$MAIN_PALETTE" "$H/.local/state/rice/palette.json"; cp "$MAIN_PALETTE" "$H/.local/state/rice/palette-Virtual-0.json"
for x in wall-next wall-prev wall-random wallpapers tiling gamemenu; do     # (what they run here only leaves a mark)
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=touch %s/out/ran-%s\nNoDisplay=true\nX-KDE-GlobalAccel-CommandShortcut=true\nX-AtomPlasma=true\n' \
        "$x" "$N" "$x" > "$XDG_DATA_HOME/applications/net.local.rice-$x.desktop"
done
start_plasma 7
rice() { HOME="$H" ATOM_RICE_ROOT="$REPO" python3 "$REPO/rice.py" "$@"; }
keys() { rice keys --json > "$N/out/$1.json" 2>> "$N/out/app.log"; }
key() { local k; for k in "$@"; do $F key $k wait 260; done; }
RIGHT=106; LEFT=105; DOWN=108; UP=103; ENTER=28; ESC=1; META=125; ALT=56
keys before
HOME="$H" python3 -c "import sys; sys.path.insert(0, '$REPO'); from atom import keys; print(keys.wake())" > "$N/out/wake.txt" 2>&1
$F keydown $META keydown $ALT key 49 keyup $ALT keyup $META wait 900
[ -e "$N/out/ran-wall-next" ] && echo yes > "$N/out/pressed" && rm "$N/out/ran-wall-next"
rice keys set clipboard Meta+V --take >> "$N/out/app.log" 2>&1
keys start
HOME="$H" ATOM_RICE_ROOT="$REPO" "$ATOM_SETTINGS_BIN" --width 1500 --height 860 atom_keys > "$N/out/settings.log" 2>&1 & app=$!
sleep 4.5; $F move 3 3 wait 200; shot page
key $DOWN $DOWN $ENTER; shot listening                                  # Control Center
$F keydown $META wait 900 keydown $ALT key 34 keyup $ALT keyup $META wait 1100 & sleep 0.5; shot held; wait $!; keys given; shot given
key $ENTER $ESC; keys cancelled
key $ENTER; $F keydown $META key 49 keyup $META wait 900; shot inuse; key $ENTER; $F wait 500; keys left   # Meta+N is Notifications'
key $ENTER; $F keydown $META key 49 keyup $META wait 900; key $LEFT $ENTER; $F wait 900; keys taken; shot taken
key $RIGHT; shot reset; key $ENTER; $F wait 1100; keys reset; shot after
key $DOWN $ENTER 14; $F wait 900; keys none; shot none                       # Notifications: Backspace
key $ENTER 34; shot plain; key $ESC                                         # a letter alone
key $UP $UP $UP $RIGHT $RIGHT $RIGHT $RIGHT $ENTER; $F wait 1100                # over to the look: "Wallpapers and theme", tried
ls "$N/out" | grep ran- > "$N/out/tried.txt"; shot tried
kill $app; stop_plasma
I
chmod +x "$t/inner.sh"
N=$(ATOM_NESTED_KEYS="$t/keys" "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 80 | tail -1)
[ -n "$out" ] && mkdir -p "$out" && cp -r "$N"/out/. "$out/"
python3 - "$N/out" <<'PY'
import json, sys
O, fail = sys.argv[1], 0
def check(name, ok, info=""):
    global fail
    print(("ok   " if ok else "FAIL ") + name + ("" if ok else f"   {info}"))
    fail |= not ok
def read(f):
    try:
        return open(f"{O}/{f}").read()
    except OSError:
        return ""
def row(shot, i):
    try:
        return next((r for r in json.loads(read(shot + ".json")) if r["id"] == i), {})
    except ValueError:
        return {}
def text(shot, i): return row(shot, i).get("text")
check("before, an application's key waits for the next login", row("before", "next").get("waits") is True, row("before", "next"))
check("the key the status widget had for the clipboard is the clipboard's now", text("before", "clipboard") == ["Meta+B"], text("before", "clipboard"))
check("told of it, KDE has it at once", text("start", "next") == ["Meta+Alt+N"] and not row("start", "next").get("waits"), read("wake.txt"))
check("and it runs", read("pressed").strip() == "yes")
check("the clipboard's key is on the list", text("start", "clipboard") == ["Meta+V"], text("start", "clipboard"))
check("the panels have theirs", [text("start", i) for i in ("control", "notifications", "calendar")] == [["Meta+S"], ["Meta+N"], ["Meta+C"]])
check("the launcher has Meta", text("start", "launcher") == ["Meta", "Alt+F1"], text("start", "launcher"))
check("a row takes the keys pressed", text("given", "control") == ["Meta+Alt+G"], text("given", "control"))
check("Esc cancels", text("cancelled", "control") == ["Meta+Alt+G"], text("cancelled", "control"))
check("a key in use stays there unless agreed", (text("left", "control"), text("left", "notifications")) == (["Meta+Alt+G"], ["Meta+N"]), (text("left", "control"), text("left", "notifications")))
check("agreed, it moves", (text("taken", "control"), text("taken", "notifications")) == (["Meta+N"], []), (text("taken", "control"), text("taken", "notifications")))
check("the reset brings its own back", text("reset", "control") == ["Meta+S"], text("reset", "control"))
check("Backspace leaves it without", text("none", "notifications") == [], text("none", "notifications"))
check("Try it does it", "ran-wallpapers" in read("tried.txt"), read("tried.txt"))
bad = [x for x in read("settings.log").splitlines() if ("AtomKeysPage" in x or "Main.qml" in x) and any(w in x for w in ("Error", "Cannot", "Unable", "not defined", "Binding loop", "not a type"))]
check("no errors in its log", not bad, bad[:3])
sys.exit(fail)
PY
