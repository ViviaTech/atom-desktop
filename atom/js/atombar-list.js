// Every panel on a present screen (atom/bar.py bars()): Atom bars (ARGS.container) with their container config
// (Layout, Style, StyleOptions) and Plasma's window settings, KDE's panels as kind "kde". Panels of unplugged screens are skipped: reading a
// config-backed property of a panel with no view crashes plasmashell.
// Plasma's scripting getter p.hiding returns "none" for WindowsGoBelow (panelVisibility=3 in plasmashellrc's live config),
// and panels have no scripting globalShortcut property (it lives in the containment's Shortcuts/global config).
var out = [];
var views = typeof ConfigFile === "function" ? ConfigFile("plasmashellrc", "PlasmaViews") : null;
panels().forEach(function (p) {
    if (p.screen < 0 || p.screen >= screenCount) return;
    var g = screenGeometry(p.screen);
    var o = {id: p.id, kind: p.type === ARGS.container ? "atom" : "kde", type: p.type, screen: p.screen,
             geometry: [g.x, g.y, g.width, g.height], location: p.location, height: p.height,
             widgets: p.widgets().map(function (w) {
                 if (w.type !== ARGS.button) return {id: w.id, type: w.type};
                 w.currentConfigGroup = ["General"];
                 return {id: w.id, type: w.type, button: String(w.readConfig("button") || "")};
             })};
    p.currentConfigGroup = ["General"];
    o.order = String(p.readConfig("AppletOrder") || "");
    if (o.kind === "atom") {
        o.layout = String(p.readConfig("Layout") || "");
        o.style = String(p.readConfig("Style") || "");
        o.styleOptions = String(p.readConfig("StyleOptions") || "");
        o.window = {};
        ["location", "alignment", "lengthMode", "offset", "minimumLength", "maximumLength", "hiding", "opacity", "floating",
         "floatingApplets"].forEach(function (k) { if (p[k] !== undefined && p[k] !== null) o.window[k] = p[k]; });
        if (o.window.hiding === "none" && views) {
            if (String(ConfigFile(views, "Panel " + p.id).readEntry("panelVisibility") || "") === "3")
                o.window.hiding = "windowsgobelow";
        }
        p.currentConfigGroup = ["Shortcuts"];
        o.window.focusShortcut = String(p.readConfig("global") || "");
    }
    out.push(o);
});
print(JSON.stringify(out));
