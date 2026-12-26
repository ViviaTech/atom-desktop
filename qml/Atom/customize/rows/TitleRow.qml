import QtQuick
import ".."

// A group's heading, or only the room over a group that has none. `scope`: it says that this one holds on every screen, where others on the sheet
// are one screen's.
SettingRow {
    id: row
    readonly property real over: row.ui.d(row.spec.first ? 0 : 16)
    height: row.name || row.spec.scope ? row.over + row.ui.d(20) : 0
    Label { y: row.over; height: row.ui.d(20); ui: row.ui; wide: true; size: 18.5; weight: 640; text: row.name; width: row.width - tag.width - row.ui.d(20) }
    Rectangle {
        id: tag
        visible: !!row.spec.scope
        anchors.right: parent.right
        y: row.over - row.ui.d(4)
        width: visible ? said.implicitWidth + row.ui.d(20) : 0; height: row.ui.d(27); radius: row.ui.d(9)
        color: row.ui.g2
        Label { id: said; anchors.centerIn: parent; ui: row.ui; dim: true; size: 15; weight: Font.DemiBold; text: row.spec.scope || "" }
    }
}
