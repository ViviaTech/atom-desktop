pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// The edge the taskbar is on: a small screen, press one of its sides.
SettingRow {
    id: row
    RowHead { id: head; row: row; now: (row.spec.of.find(e => e[0] === row.value) || ["", ""])[1] }
    Bare {
        id: pic
        host: row.host
        y: head.height
        width: row.ui.d(250); height: Math.round(width * 0.56)
        veil: 0.25
        Repeater {
            model: row.spec.of
            Press {
                id: edge
                required property var modelData
                readonly property bool across: modelData[0] === "bottom" || modelData[0] === "top"
                ui: row.ui
                on: row.value === modelData[0]
                label: "Edge: " + modelData[1]
                line: "The taskbar goes to the " + modelData[1].toLowerCase() + " of the screen."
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
}
