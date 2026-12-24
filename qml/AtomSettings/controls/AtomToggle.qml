// Atom pill toggle (height 42 or small 36, full pill radius) with embedded sliding switch track.
// Matches settings-final.html .tog.
import QtQuick
import AtomSkin 1.0

Item {
    id: tog

    required property var nav
    property string fkey: ""
    property string zone: "main"
    property string tip: ""
    property string help: ""
    property string text: ""
    property bool checked: false
    property bool small: false
    property var parentRowMark: null
    property Item sectionItem: null

    signal toggled(bool nextValue)

    implicitWidth: (small ? 6 : 8) + track.implicitWidth + 10 + lab.implicitWidth + (small ? 12 : 16)
    implicitHeight: small ? 36 : 42

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: fm.hovered ? (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12)) : (Skin.glass ?? Qt.rgba(1, 1, 1, 0.07))
        border.width: 1
        border.color: Skin.rim ?? Qt.rgba(1, 1, 1, 0.11)

        Behavior on color { ColorAnimation { duration: 140 } }
    }

    AtomSwitch {
        id: track
        x: tog.small ? 6 : 8
        anchors.verticalCenter: parent.verticalCenter
        checked: tog.checked
        small: tog.small
    }

    Text {
        id: lab
        x: track.x + track.width + 10
        anchors.verticalCenter: parent.verticalCenter
        text: tog.text
        color: Skin.ink ?? "#e6e8f0"
        font.family: Skin.uiFont || "Inter"
        font.pixelSize: tog.small ? 14 : 15
        font.weight: Font.Medium
    }

    FocusMark {
        id: fm
        anchors.fill: parent
        nav: tog.nav
        fkey: tog.fkey
        zone: tog.zone
        actionKind: "tog"
        tip: tog.tip || tog.text
        help: tog.help
        isOn: tog.checked
        lensRadius: tog.height / 2
        parentRowMark: tog.parentRowMark
        sectionItem: tog.sectionItem
        onActivated: tog.toggled(!tog.checked)
    }
}
