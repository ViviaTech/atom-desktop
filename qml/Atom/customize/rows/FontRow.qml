import QtQuick
import Atom
import Rice
import ".."

// A font: its name in its own letters. Pressed, a sheet with every one there is comes over this one (FontsRow).
SettingRow {
    id: row
    readonly property string now: String(row.is || "") || row.spec.empty || "Choose"
    Press {
        id: press
        y: head.height
        ui: row.ui
        width: row.width; height: row.ui.d(48)
        radius: row.ui.d(15)
        label: row.name + ": " + row.now
        stopLabel: row.name
        line: row.line
        onPressed: row.host.pick("font", row.path)
        Rectangle { anchors.fill: parent; radius: press.radius; color: press.lit ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
        Label { anchors { left: parent.left; leftMargin: row.ui.d(15); right: more.left; rightMargin: row.ui.d(8); verticalCenter: parent.verticalCenter } ui: row.ui; size: 17; weight: Font.Medium; text: row.now; font.family: String(row.is || "") || Tokens.font.ui }
        Sym { id: more; anchors { right: parent.right; rightMargin: row.ui.d(10); verticalCenter: parent.verticalCenter } ui: row.ui; size: 20; text: "chevron_right"; color: row.ui.dim }
    }
    RowHead { id: head; row: row }
}
