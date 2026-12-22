// The sliding switch itself, drawn only: AtomToggle and AtomOptionRow put it in the control that is pressed.
import QtQuick
import AtomSkin 1.0

Rectangle {
    id: sw

    property bool checked: false
    property bool small: false
    readonly property real knobD: small ? 15 : 18

    implicitWidth: small ? 38 : 44
    implicitHeight: small ? 22 : 26
    radius: height / 2
    color: checked ? (Skin.primary ?? "#7aa2f7") : (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12))

    Behavior on color { ColorAnimation { duration: 190 } }

    Rectangle {
        width: sw.knobD
        height: sw.knobD
        radius: height / 2
        anchors.verticalCenter: parent.verticalCenter
        x: sw.checked ? (sw.width - width - 4) : 4
        color: sw.checked ? "#ffffff" : (Skin.ink2 ?? "#a9b1d6")

        Behavior on x { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: 190 } }
    }
}
