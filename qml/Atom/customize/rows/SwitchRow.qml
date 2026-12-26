import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"

// On or off.
SettingRow {
    id: row
    readonly property bool on: row.is === true
    Press {
        id: press
        ui: row.ui
        width: row.width; height: row.ui.d(52)
        radius: row.ui.d(15)
        label: row.name
        line: row.line
        Accessible.role: Accessible.CheckBox
        Accessible.checkable: true
        Accessible.checked: row.on
        onPressed: row.give(!row.on)
        Rectangle { anchors.fill: parent; radius: press.radius; color: press.lit ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
        Sym { id: sign; visible: !!row.spec.icon; anchors { left: parent.left; leftMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; text: row.spec.icon || "" }
        Label { anchors { left: sign.visible ? sign.right : parent.left; leftMargin: row.ui.d(sign.visible ? 12 : 16); right: tog.left; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter } ui: row.ui; weight: Font.DemiBold; text: row.name }
        Toggle { id: tog; anchors { right: parent.right; rightMargin: row.ui.d(14); verticalCenter: parent.verticalCenter } pal: row.ui.pal; ui: row.ui.k * 1.16; on: row.on }
    }
}
