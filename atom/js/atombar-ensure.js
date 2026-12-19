// Bars for every screen (atom/bar.py ensure()): reads every panel, unplugged screens' too ({id, type, screen}: none
// of them config-backed, which would crash plasmashell for a panel without a view). Atom's bars are in charge when
// the main screen's bar (Plasma screen 0) is one of them (ARGS.container): then the bars on present screens take
// their screen's thickness (ARGS.heights {screen: px}), and a KDE panel there says whether it carries Panel
// Colorizer (ARGS.colorizer: one of Atom's bars from before, to convert like the main one). Prints
// {atom: bool, panels: [...]}.
var all = panels().map(function (p) { return {id: p.id, type: p.type, screen: p.screen}; });
var atom = all.some(function (p) { return p.screen === 0 && p.type === ARGS.container; });
if (atom)
    panels().forEach(function (p, i) {
        if (p.screen < 0 || p.screen >= screenCount) return;
        var h = ARGS.heights[String(p.screen)];
        if (h && p.height !== h) p.height = h;
        if (p.type !== ARGS.container) all[i].colorizer = p.widgets(ARGS.colorizer).length > 0;
    });
print(JSON.stringify({atom: atom, panels: all}));
