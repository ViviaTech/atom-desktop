import QtQuick
import Atom
import Rice
import ".."

// The words over a row's control: what it's called, at the right what it is now, and a dot once that isn't as Atom has it (BackDot).
Item {
    id: head
    required property SettingRow row
    property string now: ""                     // what it is, in words
    readonly property Ui ui: head.row.ui
    width: parent ? parent.width : 0
    visible: head.row.name !== "" && !head.row.spec.again     // (`again`: it stands under the same name already)
    height: visible ? ui.d(28) : 0
    Label { id: name; anchors { left: parent.left; verticalCenter: parent.verticalCenter; verticalCenterOffset: -head.ui.d(3) } ui: head.ui; size: 15; weight: Font.DemiBold; text: head.row.name; width: Math.min(implicitWidth, parent.width * 0.7) }
    BackDot { id: dot; anchors { left: name.right; leftMargin: head.ui.d(3); verticalCenter: name.verticalCenter } row: head.row }
    Label { visible: text !== ""; anchors { left: dot.visible ? dot.right : name.right; leftMargin: head.ui.d(8); verticalCenter: name.verticalCenter } ui: head.ui; dim: true; size: 15; text: head.row.spec.note || "" }
    Label { anchors { right: parent.right; verticalCenter: name.verticalCenter } ui: head.ui; dim: true; size: 15; text: head.now; width: Math.min(implicitWidth, parent.width - name.width - head.ui.d(36)); horizontalAlignment: Text.AlignRight }
}
