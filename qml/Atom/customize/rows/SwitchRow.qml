import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"

// On or off. `note`: what it asks for, under its name.
SettingRow {
    id: row
    readonly property bool on: row.is === true
    readonly property string note: row.spec.note || ""
    Press {
        id: press
        ui: row.ui
        width: row.width; height: Math.max(row.ui.d(row.note ? 62 : 48), words.height + row.ui.d(16))
        radius: row.ui.d(15)
        label: row.name
        line: row.line
        Accessible.role: Accessible.CheckBox
        Accessible.checkable: true
        Accessible.checked: row.on
        onPressed: row.give(!row.on)
        Rectangle { anchors.fill: parent; radius: press.radius; color: press.lit ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
        Sym { id: sign; visible: !!row.spec.icon; anchors { left: parent.left; leftMargin: row.ui.d(15); verticalCenter: parent.verticalCenter } ui: row.ui; text: row.spec.icon || "" }
        Column {
            id: words
            anchors { left: sign.visible ? sign.right : parent.left; leftMargin: row.ui.d(sign.visible ? 12 : 15); right: tog.left; rightMargin: row.ui.d(row.usual ? 10 : 34); verticalCenter: parent.verticalCenter }
            spacing: row.ui.d(3)
            Label { ui: row.ui; weight: Font.DemiBold; text: row.name; width: parent.width; wrapMode: Text.Wrap; maximumLineCount: 2; lineHeight: 0.95 }
            Label { visible: text !== ""; ui: row.ui; dim: true; text: row.note; width: parent.width }
        }
        Toggle { id: tog; anchors { right: parent.right; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter } pal: row.ui.pal; ui: row.ui.k * 1.16; on: row.on }
    }
    BackDot { x: row.width - row.ui.d(12) - tog.width - row.ui.d(6) - width; anchors.verticalCenter: press.verticalCenter; row: row }
}
