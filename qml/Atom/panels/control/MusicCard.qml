import QtQuick
import org.kde.kirigami as Kirigami
import Rice

// What's playing, and its three buttons.
Rectangle {
    id: card
    required property RicePalette pal
    property real ui: 1
    readonly property alias playing: music.present
    function u(n) { return Math.round(n * ui) }
    readonly property int stopCol: -1
    implicitHeight: u(72)
    radius: u(18)
    color: C.alpha(pal.fg, 0.055)
    border.width: 1
    border.color: C.alpha(pal.edge, Tokens.alpha.outline)
    NowPlaying { id: music; ticking: false }

    Kirigami.ShadowedImage {
        id: art
        x: card.u(10)
        anchors.verticalCenter: parent.verticalCenter
        width: card.u(52); height: width
        radius: card.u(12)
        color: C.alpha(card.pal.fg, 0.08)
        source: music.artUrl
        fillMode: Image.PreserveAspectCrop
    }
    Column {
        anchors { left: art.right; leftMargin: card.u(12); right: buttons.left; rightMargin: card.u(8); verticalCenter: parent.verticalCenter }
        Text { width: parent.width; text: music.track; elide: Text.ElideRight; color: card.pal.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: card.u(13) }
        Text { width: parent.width; text: music.artist; elide: Text.ElideRight; color: card.pal.fgDim; font.family: Tokens.font.ui; font.pixelSize: card.u(12) }
    }
    Row {
        id: buttons
        anchors { right: parent.right; rightMargin: card.u(10); verticalCenter: parent.verticalCenter }
        spacing: card.u(2)
        Repeater {
            model: [{ glyph: "skip_previous", name: "Previous" }, { glyph: music.playing ? "pause" : "play_arrow", name: "Play or pause" }, { glyph: "skip_next", name: "Next" }]
            delegate: Rectangle {
                id: b
                required property var modelData
                required property int index
                readonly property bool main: index === 1
                readonly property bool focusStop: visible
                readonly property string stopKind: "button"
                readonly property string stopLabel: modelData.name
                Accessible.role: Accessible.Button
                Accessible.name: stopLabel
                Accessible.onPressAction: activate()
                function activate() { index === 0 ? music.prev() : main ? music.toggle() : music.next() }
                width: card.u(main ? 38 : 32); height: width; radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                color: main ? C.alpha(card.pal.primary, m.containsMouse ? 0.4 : 0.28) : C.alpha(card.pal.fg, m.containsMouse ? 0.12 : 0)
                Text { anchors.centerIn: parent; text: b.modelData.glyph; color: card.pal.fg; font.family: Tokens.font.icons; font.pixelSize: card.u(20) }
                MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: b.activate() }
            }
        }
    }
}
