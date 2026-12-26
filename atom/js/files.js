// The desktop's files, on every screen that has Plasma's folder view: ARGS.write ({screen: {key: value}}) into its settings, then all of
// ARGS.keys ({key: what it is when nobody chose}) as they are.
var out = {};
desktops().forEach(function (d) {
    if (d.screen < 0 || d.screen >= screenCount || ["org.kde.plasma.folder", "org.kde.desktopcontainment"].indexOf(d.type) < 0) return;
    d.currentConfigGroup = ["General"];
    var write = ARGS.write[String(d.screen)] || {};
    for (var k in write) d.writeConfig(k, write[k]);
    if (Object.keys(write).length) d.reloadConfig();
    var has = {};
    for (var key in ARGS.keys) has[key] = d.readConfig(key, ARGS.keys[key]);
    out[d.screen] = has;
});
print(JSON.stringify(out));
