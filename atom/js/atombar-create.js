// A new, empty Atom bar for a conversion (atom/bar.py convert()): Atom's container (ARGS.container) with another
// panel's window settings (ARGS.window, set in ARGS.order) and ARGS.style. The widgets come next, moved by the bar
// itself (Bar.qml adopt()), which Plasma refuses while widgets are locked. Prints {id, born} or {error}: born = the
// screen Plasma made it on, before it moved (atom/bar.py settle_screen()).
function main() {
    if (locked) return {error: "Plasma's widgets are locked: unlock them first (right click the desktop)"};
    var p = new Panel(ARGS.container), born = p.screen;     // (Plasma's choice: the active screen)
    ARGS.order.forEach(function (k) {
        if (k in ARGS.window) {
            try { p[k] = ARGS.window[k]; } catch (e) { print("can't set " + k + ": " + e); }
        }
    });
    p.currentConfigGroup = ["General"];
    if (ARGS.style) p.writeConfig("Style", ARGS.style);
    p.reloadConfig();
    return {id: p.id, born: born};
}
print(JSON.stringify(main()));
