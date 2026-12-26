import QtQuick
import Rice

// A small button: a symbol, words, or both. `strong`: the one to press; `quiet`: no plate until it's pointed at.
Press {
    id: chip
    property string icon: ""
    property string text: ""
    property bool strong: false
    property bool quiet: false
    property real high: 40
    property real symbol: 21
    label: chip.text
    readonly property color say: chip.strong ? ui.pal.primaryInk : ui.ink
    implicitHeight: ui.d(high)
    implicitWidth: chip.text ? row.implicitWidth + ui.d(chip.strong ? 44 : 32) : implicitHeight
    radius: height / 2
    opacity: chip.enabled ? 1 : 0.28
    Rectangle {
        anchors.fill: parent
        radius: parent.radius
        color: chip.strong ? C.mix(chip.ui.pal.primary, chip.ui.ink, chip.lit ? 0.12 : 0) : chip.on ? chip.ui.g3 : chip.lit ? chip.ui.g2 : chip.quiet ? "transparent" : chip.ui.g1
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: chip.ui.d(8)
        Sym { visible: chip.icon !== ""; anchors.verticalCenter: parent.verticalCenter; ui: chip.ui; size: chip.symbol; text: chip.icon; color: chip.say }
        Label { visible: chip.text !== ""; anchors.verticalCenter: parent.verticalCenter; ui: chip.ui; size: 15.5; weight: Font.DemiBold; text: chip.text; color: chip.say }
    }
}
