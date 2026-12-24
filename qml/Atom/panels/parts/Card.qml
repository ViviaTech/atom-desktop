import QtQuick
import QtQuick.Layouts
import Rice

// A group of the control center (sound, the screens, the room): a soft glass card with a caption, an optional
// action on the caption's right (a small pill: its page, more settings), and its rows.
//
//   Card { pal: ...; ui: ...; title: "Sound"; action: "Devices"; actionIcon: "headphones"; onActionClicked: ...
//          Level { Layout.fillWidth: true; ... } }
Rectangle {
    id: card
    required property RicePalette pal
    property real ui: 1
    property string title: ""
    property string action: ""
    property string actionIcon: ""
    signal actionClicked()
    default property alias rows: body.data
    function u(n) { return Math.round(n * ui) }
    readonly property real pad: u(12)

    implicitHeight: col.implicitHeight + 2 * pad
    radius: u(20)
    color: C.alpha(pal.fg, pal.light ? 0.05 : 0.035)
    border.width: 1
    border.color: C.alpha(pal.edge, Tokens.alpha.outline)

    ColumnLayout {
        id: col
        x: card.pad; y: card.pad
        width: card.width - 2 * card.pad
        spacing: card.u(4)
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: card.u(4)
            Layout.bottomMargin: card.u(2)
            visible: card.title !== "" || card.action !== ""
            spacing: card.u(8)
            Text {
                Layout.fillWidth: true
                text: card.title
                Accessible.role: Accessible.Heading
                Accessible.name: card.title
                elide: Text.ElideRight
                color: card.pal.fgDim
                font.family: Tokens.font.ui
                font.weight: Font.DemiBold
                font.pixelSize: card.u(11)
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 0.6
            }
            Rectangle {     // the action: a pill
                id: act
                visible: card.action !== ""
                readonly property bool focusStop: visible
                readonly property string stopKind: "button"
                readonly property string stopLabel: card.action
                function activate() { card.actionClicked() }
                Accessible.role: Accessible.Button
                Accessible.name: card.action
                Accessible.description: card.title
                Accessible.onPressAction: activate()
                implicitWidth: actRow.implicitWidth + 2 * card.u(10)
                implicitHeight: card.u(26)
                radius: height / 2
                color: C.alpha(card.pal.fg, am.containsMouse ? 0.12 : 0.06)
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
                Row {
                    id: actRow
                    anchors.centerIn: parent
                    spacing: card.u(5)
                    Text {
                        visible: card.actionIcon !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.actionIcon
                        color: card.pal.fgDim
                        font.family: Tokens.font.icons
                        font.pixelSize: card.u(14)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.action
                        color: am.containsMouse ? card.pal.fg : card.pal.fgDim
                        font.family: Tokens.font.ui
                        font.weight: Font.DemiBold
                        font.pixelSize: card.u(11)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "chevron_right"
                        color: card.pal.muted
                        font.family: Tokens.font.icons
                        font.pixelSize: card.u(14)
                    }
                }
                MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: card.actionClicked() }
            }
        }
        ColumnLayout {
            id: body
            Layout.fillWidth: true
            spacing: card.u(2)
        }
    }
}
