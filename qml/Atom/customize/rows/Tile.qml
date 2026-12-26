import QtQuick
import Rice
import ".."

// The look of a thing that's on or off, on its own small plate: a symbol over a name.
Rectangle {
    id: tile
    required property Ui ui
    property bool on: false
    property bool lit: false
    property string icon: ""
    property string name: ""
    color: tile.on ? tile.ui.g3 : tile.lit ? tile.ui.g2 : tile.ui.g1
    border { width: tile.on ? tile.ui.d(1.5) : 0; color: C.alpha(tile.ui.lens, 0.6) }
    Behavior on color { ColorAnimation { duration: Tokens.fast } }
    Column {
        anchors.centerIn: parent
        width: parent.width - tile.ui.d(10)
        spacing: tile.ui.d(6)
        opacity: tile.on ? 1 : 0.62
        Sym { visible: text !== ""; anchors.horizontalCenter: parent.horizontalCenter; ui: tile.ui; size: 24; text: tile.icon }
        Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; ui: tile.ui; size: 15; weight: Font.DemiBold; text: tile.name }
    }
}
