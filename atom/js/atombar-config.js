// Writes keys of Atom bars' container config (atom/bar.py: Layout, Style, StyleOptions): ARGS.values on every Atom
// bar in ARGS.ids (empty = all). The running container takes them live. Prints the ids it wrote to.
var done = [];
panels().forEach(function (p) {
    if (p.type !== ARGS.container || p.screen < 0 || p.screen >= screenCount) return;
    if (ARGS.ids.length && ARGS.ids.indexOf(p.id) < 0) return;
    p.currentConfigGroup = ["General"];
    for (var k in ARGS.values) p.writeConfig(k, ARGS.values[k]);
    p.reloadConfig();
    done.push(p.id);
});
print(JSON.stringify(done));
