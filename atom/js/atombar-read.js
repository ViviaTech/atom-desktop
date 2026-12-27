// Reads one panel for a conversion to an Atom bar (atom/bar.py convert()): its window settings, then its widgets in
// the panel's order (AppletOrder; any it doesn't list after, by id), each with its spacer settings (a spacer's General
// group: they part the islands) and global shortcut. ARGS.id. Prints the panel or {error}.
function main() {
    var p = panelById(ARGS.id);
    if (!p) return {error: "no panel " + ARGS.id};
    if (p.screen < 0 || p.screen >= screenCount) return {error: "its screen is unplugged"};
    var out = {id: p.id, type: p.type, window: {}, widgets: []};
    ["screen", "location", "lengthMode", "alignment", "offset", "minimumLength", "maximumLength", "length", "height",
     "hiding", "floating", "floatingApplets", "opacity"].forEach(function (k) {
        var v = p[k];
        if (v !== undefined && v !== null) out.window[k] = v;
    });
    if (out.window.hiding === "none" && typeof ConfigFile === "function") {
        var views = ConfigFile("plasmashellrc", "PlasmaViews");
        if (String(ConfigFile(views, "Panel " + p.id).readEntry("panelVisibility") || "") === "3")
            out.window.hiding = "windowsgobelow";
    }
    p.currentConfigGroup = ["General"];
    var order = String(p.readConfig("AppletOrder") || "").split(";").filter(function (x) { return x.length; }).map(Number);
    var ws = p.widgets();
    ws.sort(function (a, b) {
        var i = order.indexOf(a.id), j = order.indexOf(b.id);
        return (i < 0 ? 1e9 + a.id : i) - (j < 0 ? 1e9 + b.id : j);
    });
    ws.forEach(function (w) {
        var cfg = {};
        if (w.type === ARGS.spacer) {
            w.currentConfigGroup = ["General"];
            cfg.General = {expanding: w.readConfig("expanding")};
        }
        out.widgets.push({id: w.id, type: w.type, config: cfg, shortcut: String(w.globalShortcut || "")});
    });
    return out;
}
print(JSON.stringify(main()));
