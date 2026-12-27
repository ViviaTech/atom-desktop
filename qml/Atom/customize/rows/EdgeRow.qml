pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// The edge something is on (the taskbar, the app drawer): a small screen, press one of its sides. spec.taken: the sides that
// have a taskbar, for what can't be on the same one; they're drawn, with nothing to press. spec.says: what it is that goes there.
SettingRow {
    id: row
    readonly property var taken: row.spec.taken || []
    Bare {
        id: pic
        host: row.host
        y: head.height
        width: row.ui.d(250); height: Math.round(width * 0.56)
        veil: 0.25
        Repeater {
            model: row.taken
            Rectangle {
                required property var modelData
                readonly property bool across: modelData === "bottom" || modelData === "top"
                width: across ? pic.width * 0.7 : row.ui.d(20); height: across ? row.ui.d(20) : pic.height * 0.7
                x: across ? (pic.width - width) / 2 : modelData === "left" ? row.ui.d(3) : pic.width - width - row.ui.d(3)
                y: !across ? (pic.height - height) / 2 : modelData === "top" ? row.ui.d(3) : pic.height - height - row.ui.d(3)
                radius: row.ui.d(5)
                color: C.alpha("#ffffff", 0.14)
                Label { ui: row.ui; anchors.centerIn: parent; rotation: parent.across ? 0 : parent.modelData === "left" ? -90 : 90; text: "Taskbar"; size: 12; color: C.alpha("#ffffff", 0.85) }
            }
        }
        Repeater {
            model: row.spec.of.filter(e => row.taken.indexOf(e[0]) < 0)
            Press {
                id: edge
                required property var modelData
                readonly property bool across: modelData[0] === "bottom" || modelData[0] === "top"
                ui: row.ui
                on: row.is === modelData[0]
                label: "Edge: " + modelData[1]
                line: (row.spec.says || "The taskbar") + " goes to the " + modelData[1].toLowerCase() + " of the screen."
                radius: row.ui.d(6)
                width: across ? pic.width * 0.7 : row.ui.d(28); height: across ? row.ui.d(28) : pic.height * 0.56
                x: across ? (pic.width - width) / 2 : modelData[0] === "left" ? 0 : pic.width - width - 2
                y: !across ? (pic.height - height) / 2 : modelData[0] === "top" ? 0 : pic.height - height - 2
                onPressed: row.set(modelData[0])
                Rectangle {
                    anchors.centerIn: parent
                    width: edge.across ? parent.width : row.ui.d(edge.on || edge.lit ? 13 : 9); height: edge.across ? row.ui.d(edge.on || edge.lit ? 13 : 9) : parent.height
                    radius: row.ui.d(4)
                    color: edge.on ? row.ui.pal.primary : C.alpha("#ffffff", edge.lit ? 0.75 : 0.4)
                    Behavior on color { ColorAnimation { duration: Tokens.fast } }
                }
            }
        }
    }
    RowHead { id: head; row: row; now: (row.spec.of.find(e => e[0] === row.is) || ["", ""])[1] }
}
