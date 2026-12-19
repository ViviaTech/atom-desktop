// Lays out an Atom bar from a template (atom/bar.py create() / apply()): ARGS.template holds islands of widget
// PLUGIN names; each takes a widget of that plugin already on the bar (first come), else a new one (with
// ARGS.config[plugin]: {"Group/Sub": {key: value}}; a new Glimpse, ARGS.tasks, copies the main screen's pins). Widgets on the bar the template doesn't name go to the stash:
// nothing the user added is removed. ARGS.create {screen, location, height} makes the bar first (Atom's
// container, ARGS.container); else ARGS.id names it. ARGS.style, when set, becomes its Style. The running
// container takes Layout, AppletOrder and Style live (scripting writes keys of its main.xml and the property map
// reloads). Prints {id, widgets: [ids in AppletOrder], stashed: [ids the template didn't name]} or {error}.
function main() {
    var p = null;
    if (ARGS.create) {
        if (ARGS.create.screen < 0 || ARGS.create.screen >= screenCount) return {error: "no screen " + ARGS.create.screen};
        p = new Panel(ARGS.container);
        p.screen = ARGS.create.screen;
        p.location = ARGS.create.location;
        if (ARGS.create.height) p.height = ARGS.create.height;
        p.floating = false;
        p.lengthMode = "fill";
    } else {
        p = panelById(ARGS.id);
        if (!p || p.type !== ARGS.container) return {error: "no Atom bar " + ARGS.id};
        if (p.screen < 0 || p.screen >= screenCount) return {error: "its screen is unplugged"};
    }
    // the main screen's pins, for a new Glimpse (as bars-configure.js gives KDE's bars)
    var pins = null;
    panels().forEach(function (q) {
        if (pins !== null || q.screen !== 0) return;
        q.widgets(ARGS.tasks).forEach(function (w) {
            w.currentConfigGroup = ["General"];
            var l = w.readConfig("launchers");
            if (pins === null && l && String(l).length) pins = String(l);
        });
    });
    var free = {};
    p.widgets().forEach(function (w) { (free[w.type] = free[w.type] || []).push(w.id); });
    function take(name) {
        if (free[name] && free[name].length) return free[name].shift();
        var w = p.addWidget(name);
        var cfg = (ARGS.config || {})[name] || {};
        if (name === ARGS.tasks && pins !== null && !cfg.General) cfg = {"General": {"launchers": pins}};
        for (var group in cfg) {
            w.currentConfigGroup = group.split("/");
            for (var k in cfg[group]) w.writeConfig(k, cfg[group][k]);
        }
        return w.id;
    }
    var t = ARGS.template, layout = {version: t.version || 1, zones: {}, stash: []}, order = [];
    ["start", "center", "end"].forEach(function (z) {
        layout.zones[z] = (t.zones[z] || []).map(function (isl) {
            var items = isl.widgets.map(take);
            order = order.concat(items);
            return {id: isl.id, items: items, props: isl.props || {}};
        });
    });
    layout.stash = (t.stash || []).map(take);
    var stashed = [];
    for (var type in free) stashed = stashed.concat(free[type]);
    layout.stash = layout.stash.concat(stashed);
    order = order.concat(layout.stash);
    p.currentConfigGroup = ["General"];
    p.writeConfig("Layout", JSON.stringify(layout));
    p.writeConfig("AppletOrder", order.join(";"));
    if (ARGS.style) p.writeConfig("Style", ARGS.style);
    p.reloadConfig();
    return {id: p.id, widgets: order, stashed: stashed};
}
print(JSON.stringify(main()));
