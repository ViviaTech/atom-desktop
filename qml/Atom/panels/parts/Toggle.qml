import QtQuick
import Rice

// A small on/off switch at the end of a row (the row takes the press).
Rectangle {
    id: tg
    required property RicePalette pal
    property real ui: 1
    property bool on: false
    implicitWidth: Math.round(38 * ui); implicitHeight: Math.round(22 * ui)
    radius: height / 2
    color: on ? pal.primary : C.alpha(pal.fg, 0.16)
    Behavior on color { ColorAnimation { duration: Tokens.base } }
    Rectangle {
        readonly property real gap: Math.round(3 * tg.ui)
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height - 2 * gap; width: height; radius: height / 2
        x: tg.on ? parent.width - width - gap : gap
        color: tg.on ? tg.pal.primaryInk : tg.pal.fg
        Behavior on x { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
    }
}
