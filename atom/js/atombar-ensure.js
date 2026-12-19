// Bars for every screen (atom/bar.py ensure()): reads every panel, unplugged screens' too ({id, type, screen}: none
// of them config-backed, which would crash plasmashell for a panel without a view). On present screens, Atom's bars
// (ARGS.container) take their screen's thickness (ARGS.heights {screen: px}), and a KDE panel says whether it
// carries Panel Colorizer (ARGS.colorizer: one of Atom's bars from before 2.0, to convert). KDE's other panels are
// the user's own: read, never touched. Prints {panels: [...]}.
var all = panels().map(function (p) { return {id: p.id, type: p.type, screen: p.screen}; });
panels().forEach(function (p, i) {
    if (p.screen < 0 || p.screen >= screenCount) return;
    if (p.type === ARGS.container) {
        var h = ARGS.heights[String(p.screen)];
        if (h && p.height !== h) p.height = h;
    } else {
        all[i].colorizer = p.widgets(ARGS.colorizer).length > 0;
    }
});
print(JSON.stringify({panels: all}));
