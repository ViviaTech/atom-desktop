# For the nested sessions with a home of their own (look-customize.sh, test-customize.sh ...), sourced in their inner scripts after env.sh:
#   own_home         a throwaway home ($WALLS: the wallpapers it has; $LIGHT: light interfaces), so everything happens for real in it
#   customize WHERE  the Customize page there ("taskbar material"; "": all of it)
#   R WORDS          one of Atom's commands (out/rice.log)
#   settled          waits for the commands under way
#   js CODE          Plasma's scripting            post TOPIC JSON  a message on Atom's Bus
#   K CODE...        keys, one after the other     undo, redo       Ctrl+Z, Ctrl+Shift+Z on the Customize page
#   listen           from here on the shell says what it does (Shell.debug), and what's chosen on the Customize page is still done
#   at NAME [N]      where the (Nth) thing called that is on that page: its middle      press NAME [N]   ...clicked      focus   what the keys are on
own_home() {
    local real=$HOME
    export HOME=$N/home
    mkdir -p "$HOME" && ln -sfn "$N/config" "$HOME/.config"       # (one place for what KDE's programs keep and what Atom sets of it)
    mkdir -p "$HOME"/Pictures "$HOME"/.config/atom-plasma "$HOME"/.local/state/rice "$HOME"/.local/lib/qt6 "$HOME"/.cache/rice
    cp -r "$WALLS" "$HOME/Pictures/Wallpapers"
    ln -sfn "$N/data" "$HOME/.local/share"
    ln -sfn "$REPO" "$HOME/.config/plasma-rice"
    ln -sfn "$real/.local/lib/qt6/qml" "$HOME/.local/lib/qt6/qml"
    cp "$real/.cache/rice/pad-keyboard.json" "$HOME/.cache/rice/" 2>/dev/null       # (the on-screen keyboard's letters)
    # (what reaches past a home stays off: the keyboards, the login screen's stage; Plasma's own lock screen: no greeter to try)
    cat > "$HOME/.config/atom-plasma/settings.json" <<J
{"version": 3, "modules": {"keyboard_lights": {"mode": "off"}, "login_theme": {"mode": "off"}, "boot_theme": {"mode": "off"}}, "icons": {"set": "breeze-dark"},
 "colours": {"light": $([ -n "${LIGHT:-}" ] && echo true || echo false)}, "wallpaper": {"folder": "$HOME/Pictures/Wallpapers"}, "lock": {"face": "plasma"}, "mine": {"kept": [1, 2]}}
J
    # (the last group is for a bar on the left or right, as in look-bar.sh)
    local i
    for i in 1 21; do
        printf '[PlasmaViews][Panel %s]\nfloating=0\n\n[PlasmaViews][Panel %s][Defaults]\nthickness=52\n\n' $i $i
        printf '[PlasmaViews][Panel %s][Vertical52]\nthickness=52\n\n' $i
    done > "$N/config/plasmashellrc"
}
settled() { flock -w 60 "$HOME/.local/state/rice/rice.lock" true; sleep "${1:-0.6}"; }
R() { python3 "$REPO/rice.py" "$@" >> "$N/out/rice.log" 2>&1; echo "exit $? rice.py $*" >> "$N/out/rice.log"; }
customize() { local w; read -ra w <<< "${1:-}"; R customize "${w[@]}" --screen "${2:-Virtual-0}"; }
js() { qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$1"; }
post() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post "$1" "$2" >/dev/null; }
# (the Linux key codes: Esc 1, Tab 15, Enter 28, Ctrl 29, Shift 42, Z 44, Up 103, Left 105, Right 106, Down 108)
K() { local k; for k; do $F key "$k" wait 400; done; }
undo() { $F keydown 29 wait 60 key 44 wait 60 keyup 29 wait 1500; }
redo() { $F keydown 29 wait 40 keydown 42 wait 40 key 44 wait 40 keyup 42 wait 40 keyup 29 wait 1500; }
listen() { js "desktops()[0].addWidget('com.atom.test.probe', 0, 0, 1, 1)" >/dev/null; sleep 1.5; post test '{"dry": false}'; sleep 0.3; }
at() {
    local had; had=$(wc -l < "$L"); post where "{\"name\": \"$1\"}"; sleep 0.4
    tail -n +"$((had + 1))" "$L" | python3 -c '
import json, re, sys
m = re.findall(r"ATOM customize where .*? (\[.*\])", sys.stdin.read())
b, n = json.loads(m[-1]) if m else [], int(sys.argv[1])
if len(b) < n: sys.exit(1)
x, y, w, h = b[n - 1]
print(round(x + w / 2), round(y + h / 2))' "${2:-1}" || { echo "nothing called $1" >> "$N/out/lost"; echo "2 2"; }
}
press() { $F move $(at "$@") wait 250 click wait 900; }
focus() { grep -o 'ATOM customize focus .*' "$L" | tail -1 | sed 's/^[^"]*"//; s/"$//'; }
