pragma ComponentBehavior: Bound
import QtQuick
import Rice

// Beside the desktop while its layers stand apart: what each of them is, the nearest at the top as they stand, and what isn't a layer but
// holds everywhere.
Item {
    id: names
    required property Ui ui
    property var layers: []                     // [{ id, name, icon, line, sum }], far to near
    property var every: []
    property string hot: ""                     // the layer pointed at, here or in the picture
    readonly property real near: ui.d(290)      // how wide the layers' names are, on the left
    readonly property real far: ui.d(270)       // ...and the rest's, on the right
    signal go(var to)
    signal point(string layer, bool on)         // that one is pointed at, or isn't any more

    function shines(layer) { for (let i = 0; i < named.count; i++) { const n = named.itemAt(i); if (n && n.modelData.id === layer) return n.lit } return false }

    component Name: Press {
        id: one
        required property var modelData
        ui: names.ui
        label: modelData.name
        line: modelData.line
        radius: names.ui.d(18)
        onPressed: names.go([modelData.id])
        Rectangle { anchors.fill: parent; radius: one.radius; color: one.lit || names.hot === one.modelData.id ? names.ui.g1 : "transparent"; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
    }
    Column {
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        spacing: names.ui.d(4)
        Repeater {
            id: named
            model: names.layers.slice().reverse()
            Name {
                id: ln
                width: names.near
                height: names.ui.d(64)
                onLitChanged: names.point(modelData.id, lit)
                transform: Translate { x: ln.lit || names.hot === ln.modelData.id ? names.ui.d(10) : 0; Behavior on x { NumberAnimation { duration: Tokens.morph; easing.type: Easing.OutCubic } } }
                Column {
                    anchors { left: parent.left; right: parent.right; leftMargin: names.ui.d(18); rightMargin: names.ui.d(14); verticalCenter: parent.verticalCenter }
                    spacing: names.ui.d(3)
                    Label { ui: names.ui; width: parent.width; wide: true; size: 24; weight: 620; text: ln.modelData.name }
                    Label { ui: names.ui; width: parent.width; dim: true; size: 15; text: ln.modelData.sum }
                }
            }
        }
    }
    Column {
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: names.ui.d(2)
        Label { ui: names.ui; dim: true; size: 15; weight: Font.DemiBold; text: "Everywhere"; leftPadding: names.ui.d(14); bottomPadding: names.ui.d(10) }
        Repeater {
            model: names.every
            Name {
                id: ev
                width: names.far
                height: names.ui.d(58)
                radius: names.ui.d(16)
                Sym { id: sign; anchors { left: parent.left; leftMargin: names.ui.d(14); verticalCenter: parent.verticalCenter } ui: names.ui; size: 26; text: ev.modelData.icon }
                Column {
                    anchors { left: sign.right; right: parent.right; leftMargin: names.ui.d(16); rightMargin: names.ui.d(10); verticalCenter: parent.verticalCenter }
                    spacing: names.ui.d(2)
                    Label { ui: names.ui; width: parent.width; size: 16.5; weight: Font.DemiBold; text: ev.modelData.name }
                    Label { ui: names.ui; width: parent.width; dim: true; size: 15; text: ev.modelData.sum }
                }
            }
        }
    }
}
