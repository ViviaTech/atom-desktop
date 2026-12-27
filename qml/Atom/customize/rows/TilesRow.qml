pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// Things KDE shows as pictures: the pictures are its own.
SettingRow {
    id: row
    Flow {
        width: row.width
        spacing: row.ui.d(8)
        Repeater {
            model: row.spec.items
            Press {
                id: one
                required property var modelData
                readonly property Item pic: row.c.book.picture(modelData.id)
                ui: row.ui
                on: modelData.on === true
                width: (row.width - 2 * parent.spacing) / 3; height: row.ui.d(96)
                radius: row.ui.d(14)
                label: modelData.words.join(", ")
                line: modelData.words.join(", ")
                onPressed: row.host.run(modelData.on !== undefined && (row.c.book.controls[modelData.id] || {}).kind === "check" ? "widgetFlip" : "widgetPress", modelData.id)
                Rectangle { anchors.fill: parent; radius: one.radius; color: one.lit ? row.ui.g2 : row.ui.g1; border { width: one.on ? row.ui.d(2.5) : 0; color: row.ui.lens } }
                ShaderEffectSource {
                    readonly property real fit: one.pic ? Math.min(1, (one.width - row.ui.d(16)) / Math.max(1, one.pic.width), (one.height - row.ui.d(12)) / Math.max(1, one.pic.height)) : 0
                    anchors.centerIn: parent
                    width: one.pic ? one.pic.width * fit : 0; height: one.pic ? one.pic.height * fit : 0
                    sourceItem: one.pic
                }
            }
        }
    }
}
