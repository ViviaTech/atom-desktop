pragma Singleton
import QtQuick

// Every Atom bar in this plasmashell. plasmashell runs one QML engine, so the taskbar editor (Editor) reaches each bar
// itself: its model, geometry, style and window settings, on any screen. Each Bar adds itself as it's made.
QtObject {
    id: bars
    property var list: []
    function add(b) {
        if (bars.list.indexOf(b) < 0)
            bars.list = bars.list.concat([b])
    }
    function remove(b) {
        if (bars.list.indexOf(b) >= 0)
            bars.list = bars.list.filter(x => x !== b)
    }
    function byId(id) {
        return bars.list.find(b => b.applet && b.applet.id === Number(id)) ?? null
    }
    function onScreen(name) {
        return bars.list.filter(b => b.screenName === name)
    }
}
