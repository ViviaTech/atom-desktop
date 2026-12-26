// Takes widgets off Atom's bars for good, their settings with them (atom/barwidgets.py remove()): ARGS.ids. A bar's layout follows by
// itself (Bar.qml appletRemoved()). Prints the ids that went.
var out = [];
panels().forEach(function (p) {
    if (p.type !== ARGS.container || p.screen < 0 || p.screen >= screenCount) return;
    p.widgets().forEach(function (w) {
        if (ARGS.ids.indexOf(w.id) < 0) return;
        out.push(w.id);
        w.remove();
    });
});
print(JSON.stringify(out));
