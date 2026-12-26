import QtQuick
import Rice

// The words over what stands under the picture: what it is, and what can be done there.
Item {
    id: head
    required property Ui ui
    property string name: ""
    property string hint: ""
    default property alias more: tools.data
    width: parent ? parent.width : 0
    height: ui.d(32)
    Label { id: name; x: head.ui.d(4); ui: head.ui; size: 15.5; weight: Font.DemiBold; text: head.name }
    Row { id: tools; anchors { right: parent.right; verticalCenter: name.verticalCenter } spacing: head.ui.d(6) }
    Label { anchors { right: tools.left; rightMargin: head.ui.d(tools.width ? 10 : 0); verticalCenter: name.verticalCenter } ui: head.ui; dim: true; text: head.hint; width: Math.min(implicitWidth, head.width - name.width - tools.width - head.ui.d(40)); horizontalAlignment: Text.AlignRight }
}
