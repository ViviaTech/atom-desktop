// What the widgets of the panels ARGS.ids have set (atom/barkeep.py kept()): {panel: {widget's name (a button's, ARGS.button, with which one it
// is): [each one's, in the panel's order: {"Group/Sub": {key: value}}]}}, as atombar-layout.js gives it to new ones. ARGS.internal: names
// Plasma's widgets write by themselves.
function settings(w, path, out) {
    w.currentConfigGroup = path;
    var keys = w.configKeys || [], groups = w.configGroups || [], mine = {}, any = false;
    keys.forEach(function (k) { if (ARGS.internal.indexOf(k) < 0) { mine[k] = w.readConfig(k); any = true; } });
    if (any) out[path.join("/")] = mine;
    groups.forEach(function (g) { if (ARGS.internal.indexOf(g) < 0) settings(w, path.concat(g), out); });
    w.currentConfigGroup = path;
    return out;
}
var out = {};
panels().forEach(function (p) {
    if (ARGS.ids.indexOf(p.id) < 0 || p.screen < 0 || p.screen >= screenCount) return;
    p.currentConfigGroup = ["General"];
    var order = String(p.readConfig("AppletOrder") || "").split(";").map(Number), of = out[p.id] = {};
    p.widgets().sort(function (a, b) { return order.indexOf(a.id) - order.indexOf(b.id); }).forEach(function (w) {
        var name = w.type;
        if (name === ARGS.button) {
            w.currentConfigGroup = ["General"];
            name += "#" + String(w.readConfig("button") || "");
        }
        (of[name] = of[name] || []).push(settings(w, [], {}));
    });
});
print(JSON.stringify(out));
