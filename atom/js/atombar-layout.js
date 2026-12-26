// Lays out an Atom bar from a template (atom/bar.py create() / apply()): ARGS.template holds islands of widget
// PLUGIN names (a button's, ARGS.button, with which one it is: "plugin#module/id"); each takes a widget of that name already on the bar (first come), else a new one (with
// ARGS.config[plugin]: {"Group/Sub": {key: value}}, or a list of those; a new Glimpse, ARGS.tasks, copies the main screen's pins). Widgets on the bar the template doesn't name go to the stash:
// nothing the user added is removed. ARGS.create {screen, location, height} makes the bar first (Atom's
// container, ARGS.container, with the style's window settings, ARGS.window; each one left out = Plasma's choice, as in a layout template, where Plasma has picked
// the screen and a free edge; thickness from Plasma's grid unit); else ARGS.id names it. ARGS.style, when set, becomes its Style. The running
// container takes Layout, AppletOrder and Style live (scripting writes keys of its main.xml and the property map
// reloads). Prints {id, widgets: [ids in AppletOrder], stashed: [ids the template didn't name]} or {error}; a new
// bar's also has born: the screen Plasma made it on, before it moved (atom/bar.py settle_screen()).
function main() {
    var p = null, born = null;
    if (ARGS.create) {
        var c = ARGS.create, mine = c.screen !== undefined && c.screen !== null;
        if (mine && (c.screen < 0 || c.screen >= screenCount)) return {error: "no screen " + c.screen};
        p = new Panel(ARGS.container);
        born = p.screen;                                    // (Plasma's choice: the active screen)
        if (mine) p.screen = c.screen;
        if (c.location) p.location = c.location;
        p.height = c.height || Math.round(gridUnit * 2.9);     // (today's bar at the default font: 52)
        p.floating = false;
        p.lengthMode = "fill";
        for (var key in (ARGS.window || {})) p[key] = ARGS.window[key];      // (the style's: atom/bar.py style_panel())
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
            if (pins === null && l && String(l).length) pins = String(l).split(",");       // (a list, or the running
                                                                    // Glimpse takes it for one app with a long name)
        });
    });
    var free = {};
    p.widgets().forEach(function (w) {
        var name = w.type;
        if (name === ARGS.button) {
            w.currentConfigGroup = ["General"];
            var which = String(w.readConfig("button") || "");
            if (which) name += "#" + which;
        }
        (free[name] = free[name] || []).push(w.id);
    });
    function take(name) {
        var cfg = (ARGS.config || {})[name] || {};
        if (Array.isArray(cfg)) cfg = cfg.shift() || {};       // (one for each of them, in this order)
        if (free[name] && free[name].length) return free[name].shift();
        var w = p.addWidget(name.split("#")[0]);
        if (name.indexOf(ARGS.button + "#") === 0) cfg = {"General": {"button": name.split("#")[1]}};
        if (name === ARGS.tasks && pins !== null && !cfg.General) cfg = {"General": {"launchers": pins}};
        for (var group in cfg) {
            w.currentConfigGroup = group ? group.split("/") : [];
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
    var out = {id: p.id, widgets: order, stashed: stashed};
    if (born !== null) out.born = born;
    return out;
}
print(JSON.stringify(main()));
