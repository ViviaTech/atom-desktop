import QtQuick
import Atom
import Rice
import ".."

// What has a sheet of its own: press it and that opens.
SettingRow {
    id: row
    Press {
        id: press
        ui: row.ui
        width: row.width; height: row.ui.d(56)
        radius: row.ui.d(16)
        label: row.name
        line: row.line
        onPressed: if (row.spec.to) row.host.go(row.spec.whole ? row.spec.to : row.host.at.concat(row.spec.to)); else row.host.run(row.spec.run, row.spec.with)
        Rectangle { anchors.fill: parent; radius: press.radius; color: press.lit ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
        Sym { id: sign; visible: text !== ""; anchors { left: parent.left; leftMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; text: row.spec.icon || "" }
        Label { id: name; anchors { left: sign.visible ? sign.right : parent.left; leftMargin: row.ui.d(sign.visible ? 13 : 16); verticalCenter: parent.verticalCenter } ui: row.ui; weight: Font.DemiBold; size: 15.5; text: row.name; width: Math.min(implicitWidth, row.width * 0.6) }
        Label { anchors { left: name.right; leftMargin: row.ui.d(14); right: more.left; rightMargin: row.ui.d(6); verticalCenter: parent.verticalCenter } ui: row.ui; dim: true; text: row.spec.sum || ""; horizontalAlignment: Text.AlignRight }
        Sym { id: more; anchors { right: parent.right; rightMargin: row.ui.d(12); verticalCenter: parent.verticalCenter } ui: row.ui; size: 20; text: "chevron_right"; opacity: 0.55 }
    }
}
