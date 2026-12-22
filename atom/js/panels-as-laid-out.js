// Which of KDE's panels are still as a look-and-feel package laid them out (atom/bar.py kde_panels()). Every package's
// layout script (ARGS.layouts, texts; ARGS.templates {name: text} for its loadTemplate()) runs here, where it finds the
// same grid unit, language and screens as when Plasma ran it, but with a Panel that only writes down what it's told and
// no desktops at all. A panel is as laid out when one of those has the same widgets in the same order, with the same
// settings (ARGS.internal: names of settings Plasma's widgets write by themselves), and what the script set of the
// panel itself is still so (what it left alone: ARGS.usual). The pinned apps don't count (Atom's bar takes them along),
// nor do keys. Panels of unplugged screens are skipped (reading one crashes plasmashell). Prints [{id, screen, location,
// asLaidOut, differs: how, from the closest one, launchers: its task manager's pins or ""}].
var LOOKED_AT = Object.keys(ARGS.usual), OWN = {"Shortcuts/global": true, "General/launchers": true};

function groupPath(g) {
    var parts = (Array.isArray(g) ? g : [g]).join("/").split("/").filter(function (x) { return x.length; });
    if (parts[0] === "Configuration") parts.shift();
    return parts.join("/");
}

function text(v) { return Array.isArray(v) ? v.join(",") : String(v); }

function runLayout(source, screen) {
    var made = [];
    function Recorder(type) {
        var panel = {type: type || "org.kde.panel", screen: screen, formFactor: "horizontal", list: []};
        panel.addWidget = function (name) {
            var w = {type: name, config: {}, currentConfigGroup: []};
            w.writeConfig = function (k, v) {
                var g = groupPath(w.currentConfigGroup);
                w.config[(g ? g + "/" : "") + k] = text(v);
            };
            w.readConfig = function (k, d) { return d; };
            w.reloadConfig = function () {};
            panel.list.push(w);
            return w;
        };
        panel.widgets = function (t) { return panel.list.filter(function (w) { return !t || w.type === t; }); };
        panel.writeConfig = panel.reloadConfig = panel.remove = function () {};
        panel.readConfig = function (k, d) { return d; };
        made.push(panel);
        return panel;
    }
    var none = function () { return []; };
    var stub = {writeEntry: none, readEntry: function () { return ""; }, deleteEntry: none};
    function run(source) {
        try {
            new Function("Panel", "loadTemplate", "panels", "panelIds", "panelById", "desktops", "desktopById", "desktopsForActivity",
                         "desktopForScreen", "createActivity", "setCurrentActivity", "ConfigFile", "print",
                         "gridUnit", "languageId", "screenCount", "screenGeometry", source)
                (Recorder, function (name) { if (ARGS.templates[name]) run(ARGS.templates[name]); }, function () { return made; }, [],
                 none, none, none, none, none, none, none, function () { return stub; }, none,
                 gridUnit, languageId, screenCount, screenGeometry);
        } catch (e) {}          // (what it had laid out by then counts)
    }
    run(source);
    return made;
}

function settings(o, path, out) {
    o.currentConfigGroup = path;
    var keys = o.configKeys || [], groups = o.configGroups || [];
    keys.forEach(function (k) {
        if (ARGS.internal.indexOf(k) < 0) out[path.concat(k).join("/")] = text(o.readConfig(k));
    });
    groups.forEach(function (g) {
        if (ARGS.internal.indexOf(g) < 0) settings(o, path.concat(g), out);
    });
    o.currentConfigGroup = path;
    return out;
}

// how a panel differs from a layout with the same widgets, in words ([]: it doesn't); null when they aren't the same
function differences(p, widgets, l) {
    var out = [], types = function (list) { return list.map(function (w) { return w.type; }).join(" "); };
    if (types(widgets) !== types(l.list)) return null;
    widgets.forEach(function (w, i) {
        var want = l.list[i].config, name;
        for (name in w.config) if (w.config[name] !== want[name] && !OWN[name]) out.push(w.type + " " + name);
        for (name in want) if (w.config[name] === undefined && !OWN[name]) out.push(w.type + " " + name);
    });
    LOOKED_AT.forEach(function (k) {
        var want = l[k] === undefined ? ARGS.usual[k] : l[k];
        if (want !== null && p[k] !== want && !(k === "hiding" && want === "normal" && p[k] === "none")) out.push(k);
    });
    return out;
}

var out = [];
panels().forEach(function (p) {
    if (p.type !== "org.kde.panel" || p.screen < 0 || p.screen >= screenCount) return;
    p.currentConfigGroup = ["General"];
    var order = String(p.readConfig("AppletOrder") || "").split(";").filter(function (x) { return x.length; }).map(Number);
    var at = function (w) { var i = order.indexOf(w.id); return i < 0 ? 1e9 + w.id : i; };
    var widgets = p.widgets().sort(function (a, b) { return at(a) - at(b); }).map(function (w) {
        return {type: w.type, config: settings(w, [], {})};
    });
    var closest = null;
    ARGS.layouts.forEach(function (source) {
        runLayout(source, p.screen).forEach(function (l) {
            var d = differences(p, widgets, l);
            if (d && (closest === null || d.length < closest.length)) closest = d;
        });
    });
    var tasks = widgets.filter(function (w) { return w.config["General/launchers"] !== undefined; })[0];
    out.push({id: p.id, screen: p.screen, location: p.location, asLaidOut: closest !== null && !closest.length, differs: closest || ["its widgets"],
              launchers: tasks ? tasks.config["General/launchers"] : ""});
});
print(JSON.stringify(out));
