// Takes widgets off every panel on a present screen (atom/bar.py drop()): ARGS.names, plugin names as a template has them (a
// button's with which one it is: "plugin#its name"). An Atom bar's layout follows by itself (Bar.qml appletRemoved()). Prints the
// ids of the panels that had one.
var out = [];
panels().forEach(function (p) {
    if (p.screen < 0 || p.screen >= screenCount) return;        // (a panel with no view: see atombar-list.js)
    var had = false;
    p.widgets().forEach(function (w) {
        var name = w.type;
        if (name === ARGS.button) {
            w.currentConfigGroup = ["General"];
            name += "#" + String(w.readConfig("button") || "");
        }
        if (ARGS.names.indexOf(name) < 0) return;
        w.remove();
        had = true;
    });
    if (had) out.push(p.id);
});
print(JSON.stringify(out));
