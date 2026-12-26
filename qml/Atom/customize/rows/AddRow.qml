import QtQuick
import Atom
import Rice
import ".."

// Something that can be added: press it and it's there.
SettingRow {
    id: row
    Press {
        id: press
        ui: row.ui
        width: row.width; height: row.ui.d(62)
        radius: row.ui.d(16)
        label: "Add " + row.name
        line: row.line
        onPressed: row.host.run(row.spec.run, row.spec.with)
        Rectangle { anchors.fill: parent; radius: press.radius; color: press.lit ? row.ui.g2 : "transparent"; border { width: 1; color: row.ui.rim } Behavior on color { ColorAnimation { duration: Tokens.fast } } }
        Glyph { id: sign; anchors { left: parent.left; leftMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; symbol: row.spec.symbol || row.spec.icon || (row.spec.theme ? "" : "widgets"); icon: row.spec.theme || "" }
        Column {
            anchors { left: sign.right; leftMargin: row.ui.d(13); right: plus.left; rightMargin: row.ui.d(10); verticalCenter: parent.verticalCenter }
            spacing: row.ui.d(1)
            Label { ui: row.ui; width: parent.width; size: 15.5; weight: Font.DemiBold; text: row.name }
            Label { visible: text !== ""; ui: row.ui; width: parent.width; size: 14; dim: true; text: row.line }
        }
        Sym { id: plus; anchors { right: parent.right; rightMargin: row.ui.d(14); verticalCenter: parent.verticalCenter } ui: row.ui; text: "add"; opacity: press.lit ? 1 : 0.6 }
    }
}
