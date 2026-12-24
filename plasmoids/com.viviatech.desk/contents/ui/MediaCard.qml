import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.kirigami as Kirigami
import Rice

// The music card's face (MediaWindow): the album art blurred into the glass, the art itself, the title and the artist over
// the card's whole width, a thin progress line. Under the pointer the controls slide in over the end of the words, which
// fade out softly before them.
Item {
    id: mc
    required property RicePalette pal
    property var m: null                        // NowPlaying
    property bool hovered: false
    readonly property real bh: height
    readonly property string art: m ? m.artUrl : ""
    readonly property real radius: Math.min(Tokens.radius.lg, bh / 2)
    property real shown: hovered ? 1 : 0        // how far the controls are in
    Behavior on shown { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }

    // the glass: the art, blurred, under the palette's surface, clipped to the card
    Item {
        id: glass
        anchors.fill: parent
        layer.enabled: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: shape
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        Rectangle { anchors.fill: parent; color: mc.pal.surfaceLowest }
        Image {
            anchors.fill: parent
            source: mc.art
            visible: status === Image.Ready
            fillMode: Image.PreserveAspectCrop
            sourceSize.width: 192
            asynchronous: true
            layer.enabled: true
            layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 48; saturation: 0.25 }
        }
        Rectangle { anchors.fill: parent; color: C.alpha(mc.pal.surfaceLowest, mc.pal.light ? 0.5 : 0.6) }
        Rectangle {     // a breath of light along the top, like the islands
            anchors { left: parent.left; right: parent.right; top: parent.top }
            height: parent.height * 0.5
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(1, 1, 1, mc.pal.light ? 0.25 : 0.06) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }
    Rectangle {
        id: shape
        anchors.fill: parent
        radius: mc.radius
        visible: false
        layer.enabled: true
    }
    Rectangle {
        anchors.fill: parent
        radius: mc.radius
        color: "transparent"
        border.width: 1
        border.color: C.alpha(mc.pal.edge, 0.14)
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: Math.round(mc.bh * 0.14)
        spacing: Math.round(mc.bh * 0.16)

        Kirigami.ShadowedImage {
            id: cover
            Layout.fillHeight: true
            Layout.preferredWidth: height
            radius: Tokens.radius.sm
            color: C.alpha(mc.pal.fg, 0.08)
            source: mc.art
            sourceSize.width: 160
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            Text {
                anchors.centerIn: parent
                visible: cover.status !== Image.Ready
                text: "music_note"
                color: mc.pal.fgDim
                font.family: Tokens.font.icons
                font.pixelSize: Math.round(cover.height * 0.5)
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.rightMargin: Math.round(mc.bh * 0.06)
            spacing: Math.round(mc.bh * 0.04)
            ColumnLayout {
                id: words
                Layout.fillWidth: true
                spacing: parent.spacing
                layer.enabled: mc.shown > 0
                layer.effect: MultiEffect { maskEnabled: true; maskSource: ends; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
                Text {
                    objectName: "title"
                    Layout.fillWidth: true
                    text: mc.m ? mc.m.track : ""
                    elide: Text.ElideRight
                    color: mc.pal.fg
                    font.family: Tokens.font.ui
                    font.weight: Font.Bold
                    font.pixelSize: Math.max(11, Math.round(mc.bh * 0.17))
                }
                Text {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: mc.m ? mc.m.artist : ""
                    elide: Text.ElideRight
                    color: mc.pal.fgDim
                    font.family: Tokens.font.ui
                    font.pixelSize: Math.max(10, Math.round(mc.bh * 0.135))
                }
            }
            Item {          // progress
                id: line
                Layout.fillWidth: true
                Layout.topMargin: Math.round(mc.bh * 0.04)
                implicitHeight: 3
                visible: mc.m && mc.m.length > 0
                Rectangle { anchors.fill: parent; radius: 1.5; color: C.alpha(mc.pal.fg, 0.14) }
                Rectangle {
                    height: parent.height
                    radius: 1.5
                    width: mc.m ? parent.width * Math.max(0, Math.min(1, mc.m.position / Math.max(1, mc.m.length))) : 0
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: mc.pal.primary }
                        GradientStop { position: 1; color: mc.pal.tertiary }
                    }
                }
            }
        }
    }
    // the words up to the controls, then nothing over the width of a letter or three
    Rectangle {
        id: ends
        width: words.width; height: words.height
        visible: false
        layer.enabled: true
        readonly property real cut: 1 - mc.shown * Math.min(1, (keys.width - Math.round(mc.bh * 0.06)) / Math.max(1, width))
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: Math.max(0, ends.cut - mc.shown * 0.22); color: "black" }
            GradientStop { position: Math.max(0.001, ends.cut); color: mc.shown > 0 ? "transparent" : "black" }
        }
    }
    Row {           // controls, on hover: level with the words
        id: keys
        objectName: "keys"
        anchors { right: parent.right; rightMargin: Math.round(mc.bh * 0.1); verticalCenter: parent.verticalCenter
                  verticalCenterOffset: line.visible ? -Math.round(mc.bh * 0.06) : 0 }
        spacing: 0
        opacity: mc.shown
        visible: opacity > 0
        transform: Translate { x: (1 - mc.shown) * Math.round(mc.bh * 0.25) }
        IconButton { anchors.verticalCenter: parent.verticalCenter; palette: mc.pal; size: Math.round(mc.bh * 0.36); icon: "skip_previous"; enabled: mc.m && mc.m.canPrev; onClicked: mc.m.prev() }
        IconButton {
            anchors.verticalCenter: parent.verticalCenter
            palette: mc.pal
            size: Math.round(mc.bh * 0.42)
            icon: mc.m && mc.m.playing ? "pause" : "play_arrow"
            filled: true
            enabled: mc.m && mc.m.canToggle
            onClicked: mc.m.toggle()
        }
        IconButton { anchors.verticalCenter: parent.verticalCenter; palette: mc.pal; size: Math.round(mc.bh * 0.36); icon: "skip_next"; enabled: mc.m && mc.m.canNext; onClicked: mc.m.next() }
    }
}
