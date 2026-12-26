import QtQuick
import Atom
import Rice
import ".."

// The words over a row's control: what it's called, at the right what it is now, and a dot once that isn't as Atom has it: press it and
// it is again.
Item {
    id: head
    required property SettingRow row
    property string now: ""                     // what it is, in words
    readonly property Ui ui: head.row.ui
    property real room: 0                       // under it
    width: parent ? parent.width : 0
    visible: head.row.name !== "" && !head.row.spec.again     // (`again`: it stands under the same name already)
    height: visible ? ui.d(28) : 0
    Label { id: name; anchors { left: parent.left; verticalCenter: parent.verticalCenter; verticalCenterOffset: -head.ui.d(2) } ui: head.ui; size: 15; weight: Font.DemiBold; text: head.row.name; width: Math.min(implicitWidth, parent.width * 0.7) }
    Press {
        anchors { left: name.right; leftMargin: head.ui.d(4); verticalCenter: name.verticalCenter }
        ui: head.ui
        visible: !head.row.usual
        label: "Back to normal: " + head.row.name
        line: "As Atom has it: " + head.row.c.text(head.row.option, head.row.option.default) + "."
        width: head.ui.d(24); height: width
        radius: width / 2
        ringGap: 0
        onPressed: head.row.set(head.row.option.default)
        Rectangle { anchors.centerIn: parent; width: head.ui.d(parent.lit ? 20 : 7); height: width; radius: width / 2; color: parent.lit ? head.ui.g3 : head.ui.pal.primary; Behavior on width { NumberAnimation { duration: Tokens.fast } } }
        Sym { anchors.centerIn: parent; ui: head.ui; size: 15; text: "undo"; opacity: parent.lit ? 1 : 0 }
    }
    Label { anchors { right: parent.right; verticalCenter: name.verticalCenter } ui: head.ui; dim: true; size: 15; text: head.now; width: Math.min(implicitWidth, parent.width - name.width - head.ui.d(50)); horizontalAlignment: Text.AlignRight }
}
