# For the look deck's nested sessions (look-deck.sh, test-look.sh), sourced in their inner scripts after env.sh:
#   deck_home        a throwaway home ($WALLS: the wallpapers it has; $LIGHT: light interfaces), so everything happens for real in it
#   deck TAB         opens the deck on that tab
#   R WORDS          one of Atom's commands (out/rice.log)
#   settled          waits for the commands under way
deck_home() {
    local real=$HOME
    export HOME=$N/home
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
deck() { qdbus6 org.kde.plasmashell /Atom org.viviatech.Atom.Post look "{\"op\":\"edit\",\"tab\":\"$1\",\"screen\":\"${2:-Virtual-0}\"}" >/dev/null; }
