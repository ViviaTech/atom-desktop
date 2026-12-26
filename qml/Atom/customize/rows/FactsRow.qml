pragma ComponentBehavior: Bound
import QtQuick
import Rice
import ".."

// What something is, one fact to a line: `of` [[symbol, what, which]].
SettingRow {
    id: row
    readonly property real wide: Math.min(row.ui.d(190), (row.spec.of || []).reduce((w, f) => Math.max(w, ruler.advanceWidth(f[1])), 0) + row.ui.d(8))      // (as wide as the longest name)
    FontMetrics { id: ruler; font { family: Tokens.font.ui; pixelSize: row.ui.d(15); weight: Font.Medium } }
    RowHead { id: head; row: row }
    Column {
        y: head.height
        width: row.width
        spacing: row.ui.d(6)
        Repeater {
            model: row.spec.of || []
            Item {
                id: fact
                required property var modelData
                width: row.width; height: Math.max(row.ui.d(30), which.height + row.ui.d(8))
                Sym { id: sign; y: row.ui.d(4); height: row.ui.d(22); ui: row.ui; size: 21; text: fact.modelData[0]; color: row.ui.dim }
                Label { id: what; y: row.ui.d(4); height: row.ui.d(22); anchors { left: sign.right; leftMargin: row.ui.d(12) } width: row.wide; ui: row.ui; dim: true; text: fact.modelData[1] }
                Label { id: which; y: row.ui.d(4); anchors { left: what.right; leftMargin: row.ui.d(8); right: parent.right } ui: row.ui; weight: long ? Font.Medium : Font.DemiBold; readonly property bool long: text.length > 60; text: fact.modelData[2]; wrapMode: Text.Wrap; lineHeight: 1.2 }
            }
        }
    }
}
