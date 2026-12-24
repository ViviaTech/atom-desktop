import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import Rice

// A row of a panel's list page (a network, a device, a time): an icon, a name and a word about it; lit while on. What's put
// inside it sits under the words and grows it (a password's field); `end` holds what's at its right (a switch).
Rectangle {
    id: row
    required property RicePalette pal
    property real ui: 1
    property string glyph: ""
    property string iconName: ""
    property string title: ""
    property string sub: ""
    property bool on: false
    property bool bad: false                // the word is about something that went wrong
    property bool busy: false               // it's working on it: a small spinner where its icon is
    property bool quiet: false              // a way on (Add a device), not a thing of the list
    signal clicked()
    property bool open: false               // what's inside it shows (never read off its children: hidden with it, they'd keep it shut)
    default property alias inside: body.data
    property alias end: tail.data
    function u(n) { return Math.round(n * ui) }
    readonly property bool focusStop: visible
    readonly property string stopKind: "row"
    function activate() { row.clicked() }
    Accessible.role: Accessible.Button
    Accessible.name: row.title
    Accessible.description: row.sub
    Accessible.onPressAction: row.clicked()

    Layout.fillWidth: true
    implicitHeight: u(52) + (body.visible ? body.implicitHeight + u(12) : 0)
    Behavior on implicitHeight { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
    clip: body.visible
    radius: u(16)
    color: on ? C.alpha(pal.primary, m.containsMouse ? 0.26 : 0.18) : C.alpha(pal.fg, m.containsMouse ? 0.09 : quiet ? 0 : 0.04)
    border.width: on || quiet ? 1 : 0
    border.color: on ? C.alpha(pal.primary, 0.5) : C.alpha(pal.fg, 0.14)
    Behavior on color { ColorAnimation { duration: Tokens.fast } }

    MouseArea { id: m; width: parent.width; height: row.u(52); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: row.clicked() }
    Item {
        width: parent.width; height: row.u(52)
        Busy { visible: row.busy; running: row.busy; x: row.u(15); anchors.verticalCenter: parent.verticalCenter; color: row.pal.primary; implicitWidth: row.u(18); implicitHeight: row.u(18) }
        Text {
            visible: row.glyph !== "" && !row.busy
            x: row.u(14)
            anchors.verticalCenter: parent.verticalCenter
            text: row.glyph
            color: row.on ? row.pal.primary : row.pal.fgDim
            font.family: Tokens.font.icons
            font.pixelSize: row.u(20)
        }
        Kirigami.Icon {
            visible: row.glyph === "" && row.iconName !== ""
            x: row.u(12)
            anchors.verticalCenter: parent.verticalCenter
            width: row.u(24); height: width
            source: row.iconName
        }
        Column {
            anchors { left: parent.left; leftMargin: row.u(48); right: tail.left; rightMargin: row.u(12); verticalCenter: parent.verticalCenter }
            Text { width: parent.width; text: row.title; elide: Text.ElideRight; color: row.pal.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: row.u(13) }
            Text { width: parent.width; visible: text !== ""; text: row.sub; elide: Text.ElideRight; color: row.bad ? row.pal.bad : row.pal.fgSmall; font.family: Tokens.font.ui; font.pixelSize: row.u(11) }
        }
        Row {
            id: tail
            anchors { right: parent.right; rightMargin: children.length ? row.u(14) : 0; verticalCenter: parent.verticalCenter }
            spacing: row.u(8)
        }
    }
    ColumnLayout {
        id: body
        visible: row.open
        x: row.u(14); y: row.u(52)
        width: row.width - 2 * x
        spacing: row.u(8)
    }
}
