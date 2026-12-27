// KWin's windows as the Customize page draws them (qml/Atom/customize: the desktop taken apart), said on Atom's Bus (topic "windows")
// now and whenever one comes, goes, moves or changes places in the stack. Atom.Native's KWinScript runs it while the page is open.
//   [{ id, cls, screen, layer, type, desktop, dock, normal, x, y, w, h, bx, by, bw, bh }], from the bottom of the stack to its top
// x, y, w, h: its frame; bx ... bh: what it draws on, shadow included. Global logical px.
var said = "";
var soon = new QTimer();
soon.singleShot = true;
soon.interval = 16;
soon.timeout.connect(say);

function one(w) {
    var f = w.frameGeometry, b = w.bufferGeometry;
    return { id: String(w.internalId).replace(/[{}]/g, ""), cls: String(w.resourceClass || ""), screen: w.output ? String(w.output.name) : "",
             layer: w.layer, type: w.windowType, desktop: w.desktopWindow, dock: w.dock, normal: w.normalWindow,
             x: f.x, y: f.y, w: f.width, h: f.height, bx: b.x, by: b.y, bw: b.width, bh: b.height };
}
function shows(w) {
    return !w.deleted && !w.minimized && !w.hidden && w.frameGeometry.width > 0
        && (w.onAllDesktops || !w.desktops || w.desktops.length === 0 || w.desktops.indexOf(workspace.currentDesktop) >= 0);
}
function say() {
    var now = JSON.stringify(workspace.stackingOrder.filter(shows).map(one));
    if (now === said) return;
    said = now;
    callDBus("org.kde.plasmashell", "/Atom", "org.viviatech.Atom", "Post", "windows", now);
}
function ask() { if (!soon.active) soon.start(); }
function watch(w) {
    w.frameGeometryChanged.connect(ask);
    w.minimizedChanged.connect(ask);
    if (w.hiddenChanged) w.hiddenChanged.connect(ask);
    w.outputChanged.connect(ask);
    w.stackingOrderChanged.connect(ask);
}
workspace.windowList().forEach(watch);
workspace.windowAdded.connect(function (w) { watch(w); ask(); });
workspace.windowRemoved.connect(ask);
workspace.currentDesktopChanged.connect(ask);
say();
