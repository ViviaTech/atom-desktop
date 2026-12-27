// KDE's own widgets on the desktops (atom/desk/kde.py). ARGS.op:
//   list     those on the desktops ARGS.desks: [{id, desk, plugin, box: {x, y, w, h}, set: {"Group/Sub": {key: value}}}]; Atom's own aren't there
//   add      ARGS.plugin on the desktop ARGS.desk at ARGS.box (no size: its own), with what it had set (ARGS.set): {id} or {error}
//   remove   the one with the id ARGS.id: true when it was there
var OURS = /^com\.(viviatech|atom)\./;
function settings(w, path, out) {
    w.currentConfigGroup = path;
    var keys = w.configKeys || [], groups = w.configGroups || [], mine = {}, any = false;
    keys.forEach(function (k) { if (ARGS.internal.indexOf(k) < 0) { mine[k] = w.readConfig(k); any = true; } });
    if (any) out[path.join("/")] = mine;
    groups.forEach(function (g) { if (ARGS.internal.indexOf(g) < 0) settings(w, path.concat(g), out); });
    w.currentConfigGroup = path;
    return out;
}
function theirs(d) { return d.widgets().filter(function (w) { return !OURS.test(w.type); }); }
function live(d) { return d.screen >= 0 && d.screen < screenCount; }
var said = null;
if (ARGS.op === "list") {
    said = [];
    desktops().forEach(function (d) {
        if (!live(d) || ARGS.desks.indexOf(d.id) < 0) return;
        theirs(d).forEach(function (w) {
            var g = w.geometry;
            said.push({id: w.id, desk: d.id, plugin: w.type, box: {x: Math.round(g.x), y: Math.round(g.y), w: Math.round(g.width), h: Math.round(g.height)}, set: settings(w, [], {})});
        });
    });
} else if (ARGS.op === "add") {
    said = {error: "that desktop isn't there"};
    desktops().forEach(function (d) {
        if (d.id !== ARGS.desk || !live(d)) return;
        var b = ARGS.box, w = d.addWidget(ARGS.plugin, b.x, b.y, b.w || 0, b.h || 0);
        if (!w) { said = {error: "Plasma can't put " + ARGS.plugin + " there"}; return; }
        for (var group in (ARGS.set || {})) {
            w.currentConfigGroup = group ? group.split("/") : [];
            for (var k in ARGS.set[group]) w.writeConfig(k, ARGS.set[group][k]);
        }
        w.reloadConfig();
        said = {id: w.id};
    });
} else if (ARGS.op === "remove") {
    said = false;
    desktops().forEach(function (d) { theirs(d).forEach(function (w) { if (w.id === ARGS.id) { w.remove(); said = true; } }); });
}
print(JSON.stringify(said));
