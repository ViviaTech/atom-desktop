pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// Things that have a sheet of their own, one under the other: { key, to, name, sum, icon, symbol }. `moves`: they stand in an order, and Left
// and Right change it.
SettingRow {
    id: row
    function step(q, by) { row.host.run("moveWidget", [Number(q.key), by]) }
    Column {
        width: row.width
        spacing: row.ui.d(6)
        Repeater {
            model: row.spec.of
            Press {
                id: one
                required property var modelData
                required property int index
                ui: row.ui
                width: row.width; height: row.ui.d(50)
                radius: row.ui.d(15)
                label: modelData.name
                line: row.spec.moves ? "Its settings. Left and Right move it." : "Its place, its look, and what's on it."
                stopKind: row.spec.moves ? "level" : "button"
                function stepBy(n) { row.step(modelData, n) }
                onPressed: row.host.go(row.host.at.concat(modelData.to))
                Rectangle { anchors.fill: parent; radius: one.radius; color: one.lit ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                Glyph { id: sign; anchors { left: parent.left; leftMargin: row.ui.d(15); verticalCenter: parent.verticalCenter } ui: row.ui; symbol: one.modelData.symbol || (row.spec.moves ? "" : one.modelData.icon); icon: one.modelData.icon || "" }
                Label { id: name; anchors { left: sign.right; leftMargin: row.ui.d(12); verticalCenter: parent.verticalCenter } ui: row.ui; weight: Font.DemiBold; text: one.modelData.name; width: Math.min(implicitWidth, row.width * 0.6) }
                Label { anchors { left: name.right; leftMargin: row.ui.d(12); right: more.left; rightMargin: row.ui.d(6); verticalCenter: parent.verticalCenter } ui: row.ui; dim: true; text: one.modelData.sum || ""; horizontalAlignment: Text.AlignRight }
                Sym { id: more; anchors { right: parent.right; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter } ui: row.ui; size: 20; text: "chevron_right"; opacity: 0.55 }
            }
        }
    }
}
