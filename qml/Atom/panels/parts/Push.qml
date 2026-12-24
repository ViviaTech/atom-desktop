import QtQuick
import Rice

// A small button with words in a panel (Connect, Turn on). `strong`: the one to press.
Rectangle {
    id: ps
    required property RicePalette pal
    property real ui: 1
    property string text: ""
    property string icon: ""
    property bool strong: false
    property bool small: false
    signal clicked()
    function u(n) { return Math.round(n * ui) }
    readonly property bool focusStop: visible && enabled && opacity > 0.5
    readonly property string stopKind: "button"
    readonly property string stopLabel: ps.text
    function activate() { ps.clicked() }
    Accessible.role: Accessible.Button
    Accessible.name: ps.text
    Accessible.onPressAction: ps.clicked()

    implicitWidth: words.implicitWidth + 2 * u(small ? 8 : 14)
    implicitHeight: u(small ? 28 : 34)
    radius: height / 2
    opacity: enabled ? 1 : 0.5
    color: strong ? C.alpha(pal.primary, m.containsMouse ? 0.88 : 1) : C.alpha(pal.fg, m.pressed ? 0.15 : m.containsMouse ? 0.12 : 0.07)
    Behavior on color { ColorAnimation { duration: Tokens.fast } }
    Row {
        id: words
        anchors.centerIn: parent
        spacing: ps.u(5)
        Text { visible: ps.icon !== ""; anchors.verticalCenter: parent.verticalCenter; text: ps.icon; color: name.color; font.family: Tokens.font.icons; font.pixelSize: ps.u(16) }
        Text { id: name; anchors.verticalCenter: parent.verticalCenter; text: ps.text; color: ps.strong ? ps.pal.primaryInk : ps.pal.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: ps.u(ps.small ? 11 : 12) }
    }
    MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ps.clicked() }
}
