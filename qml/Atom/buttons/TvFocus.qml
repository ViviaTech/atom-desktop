import QtCore
import QtQuick
import Atom
import Rice

// Only the TV lit, on or off (bin/tv-focus.py): there while it's on, or while a TV is and it would change something, as
// the Control Center's tile (qml/Atom/panels/Control.qml).
BarButton {
    id: b
    readonly property string stateDir: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.local/state/rice"
    WatchedJson { id: focusFile; path: b.stateDir + "/tv-focus.json" }
    WatchedJson { id: presentFile; path: b.stateDir + "/tv-present.json" }
    readonly property var seen: presentFile.value && presentFile.value.tv ? presentFile.value.tv : null
    readonly property bool on: !!(focusFile.value && focusFile.value.on) || !!(presentFile.value && presentFile.value.alone)

    present: b.on || !!(presentFile.value && presentFile.value.ready)
    lit: b.on
    tip: b.on ? "Only " + (b.seen && b.seen.name ? b.seen.name : "the TV") + " is lit. Click for the other screens"
              : "Only the TV stays lit, the desk's windows wait"
    RiceShell { id: sh }
    onClicked: {
        if (b.dry)
            console.warn("ATOM tv-focus run", b.on ? "off" : "on")
        else
            sh.connectSource('python3 "$HOME/.config/plasma-rice/bin/tv-focus.py" ' + (b.on ? "off" : "on") + " #tvfocus")
    }
}
