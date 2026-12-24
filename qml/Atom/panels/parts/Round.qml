import QtQuick
import Rice

// A quick toggle as a labelled circle (the control center's smaller switches): lit in the accent while on. With `more`, its
// label opens its page (Do Not Disturb's times, the VPNs, the HDR screens).
Item {
    id: rd
    required property RicePalette pal
    property real ui: 1
    property string icon: ""
    property string label: ""
    property bool on: false
    property bool more: false
    property bool busy: false
    signal toggled()
    signal opened()
    function u(n) { return Math.round(n * ui) }
    // the panel's keys and pad (Control.qml walks these): Enter toggles, the Menu key opens its page
    readonly property bool focusStop: visible
    readonly property string stopKind: "tile"
    readonly property Item ringItem: disc
    function activate() { rd.toggled() }
    function menu() { if (rd.more) rd.opened() }
    Accessible.role: Accessible.CheckBox
    Accessible.name: rd.label
    Accessible.checked: rd.on
    Accessible.onPressAction: rd.toggled()
    Accessible.onToggleAction: rd.toggled()

    implicitWidth: u(90)
    implicitHeight: disc.height + u(5) + words.height

    Rectangle {
        id: disc
        anchors.horizontalCenter: parent.horizontalCenter
        width: rd.u(50); height: width; radius: width / 2
        color: rd.on ? C.alpha(rd.pal.primary, dm.containsMouse ? 0.88 : 1) : C.alpha(rd.pal.fg, dm.pressed ? 0.15 : dm.containsMouse ? 0.12 : 0.08)
        Behavior on color { ColorAnimation { duration: Tokens.base } }
        scale: dm.pressed ? 0.94 : 1
        Behavior on scale { NumberAnimation { duration: Tokens.fast; easing.type: Tokens.enter } }
        Text {
            anchors.centerIn: parent
            text: rd.icon
            color: rd.on ? rd.pal.primaryInk : rd.pal.fg
            opacity: rd.busy ? 0.5 : 1
            font.family: Tokens.font.icons
            font.pixelSize: rd.u(22)
            Behavior on color { ColorAnimation { duration: Tokens.base } }
        }
        MouseArea { id: dm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: rd.toggled() }
    }
    Row {
        id: words
        anchors { horizontalCenter: parent.horizontalCenter; top: disc.bottom; topMargin: rd.u(5) }
        height: rd.u(16)
        Text {
            id: name
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, rd.width - (rd.more ? chev.width : 0))
            text: rd.label
            elide: Text.ElideRight
            color: lm.containsMouse && rd.more ? rd.pal.fg : rd.pal.fgSmall
            font.family: Tokens.font.ui
            font.weight: Font.Medium
            font.pixelSize: rd.u(11)
        }
        Text {
            id: chev
            visible: rd.more
            anchors.verticalCenter: parent.verticalCenter
            width: rd.u(13)
            text: "chevron_right"
            color: name.color
            font.family: Tokens.font.icons
            font.pixelSize: rd.u(14)
        }
    }
    MouseArea {
        id: lm
        anchors { left: parent.left; right: parent.right; top: words.top; topMargin: -rd.u(3); bottom: words.bottom; bottomMargin: -rd.u(3) }
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: rd.more ? rd.opened() : rd.toggled()
    }
}
