pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// The screens side by side as they stand on the desk, each with its picture, its name and its size: press one to change that one. The one that
// leads says so.
SettingRow {
    id: row
    readonly property var list: row.c.screens.slice().sort((a, b) => a.x - b.x || a.y - b.y)
    readonly property real gap: row.ui.d(10)
    readonly property real all: row.list.reduce((n, s) => n + s.w, 0)
    // (a very small one beside a very big one keeps room for its name)
    readonly property var wide: {
        if (!row.list.length || !(row.all > 0)) return []
        const room = row.width - (row.list.length - 1) * row.gap, w = row.list.map(s => Math.max(row.ui.d(104), room * s.w / row.all)), over = room / w.reduce((a, b) => a + b, 0)
        return w.map(x => x * over)
    }
    Row {
        id: line
        width: row.width
        spacing: row.gap
        readonly property real tall: row.list.length ? Math.max(...row.list.map((s, i) => (row.wide[i] || 0) * s.h / Math.max(1, s.w))) : 0
        height: row.list.length ? tall + row.ui.d(58) : 0
        Repeater {
            model: row.list
            Press {
                id: scr
                required property var modelData
                required property int index
                ui: row.ui
                on: row.c.all || row.c.shown.id === modelData.id
                label: modelData.label
                line: "Change " + modelData.label + (modelData.lead ? ". It leads: its wallpaper colours the apps, the keyboards and the login." : ".")
                width: row.wide[scr.index]; height: line.height
                radius: row.ui.d(12)
                readonly property Item ringItem: pic
                onPressed: row.host.run("aim", modelData.name)
                Item {
                    id: pic
                    property real radius: row.ui.d(12)
                    width: parent.width; height: Math.round(width * scr.modelData.h / scr.modelData.w)
                    y: line.tall - height
                    RoundImage { anchors.fill: parent; radius: pic.radius; shadow: false; source: row.c.model.pic(scr.modelData.thumb); fill: row.ui.g1; opacity: scr.on ? 1 : scr.lit ? 0.8 : 0.55; Behavior on opacity { NumberAnimation { duration: Tokens.base } } }
                    Rectangle { anchors { fill: parent; margins: scr.on ? -row.ui.d(2.5) : 0 } radius: pic.radius + (scr.on ? row.ui.d(2.5) : 0); color: "transparent"; border { width: scr.on ? row.ui.d(2.5) : 1; color: scr.on ? row.ui.lens : row.ui.rim } }
                    Rectangle {
                        visible: scr.modelData.lead === true
                        x: row.ui.d(7); y: row.ui.d(7)
                        width: Math.min(parent.width - 2 * x, says.width + row.ui.d(16)); height: row.ui.d(27); radius: row.ui.d(9)
                        color: Qt.rgba(0, 0, 0, 0.66)
                        clip: true
                        Row { id: says; x: row.ui.d(7); anchors.verticalCenter: parent.verticalCenter; spacing: row.ui.d(4); Sym { ui: row.ui; size: 16; text: "star"; color: "#ffffff" } Label { ui: row.ui; weight: Font.DemiBold; text: "Leads"; color: "#ffffff" } }
                    }
                }
                Column {
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    spacing: row.ui.d(3)
                    Label { ui: row.ui; width: parent.width; horizontalAlignment: Text.AlignHCenter; weight: Font.DemiBold; dim: !scr.on; elide: Text.ElideMiddle; text: scr.modelData.label }
                    Label { ui: row.ui; width: parent.width; horizontalAlignment: Text.AlignHCenter; dim: true; text: row.c.text(row.c.option("ui.size"), row.c.on("ui.size", scr.modelData)) }
                }
            }
        }
    }
}
