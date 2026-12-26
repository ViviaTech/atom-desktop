pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// Under the picture on Pointer: room to try the one that's picked, at its size. It's a picture of it that follows the hand, so it's the new one at
// once, whatever the desktop shows yet.
Item {
    id: tray
    required property Ui ui
    required property Here c
    required property var host
    readonly property var of: (tray.c.pointer || {}).pictures || ({})
    readonly property real size: Number(tray.c.get("pointer.size")) || 24
    height: head.height + tray.ui.d(190)
    TrayHead { id: head; ui: tray.ui; name: "Try it"; hint: "Move, shake and click in here" }
    Rectangle {
        id: box
        y: head.height
        width: parent.width; height: tray.ui.d(190)
        radius: tray.ui.d(24)
        color: tray.ui.g1
        clip: true
        // things it changes over
        component Thing: Item {
            id: thing
            required property string shape
            required property string name
            required property string icon
            width: tray.ui.d(150); height: tray.ui.d(110)
            readonly property bool over: hand.containsMouse && hand.mouseX >= x + row.x && hand.mouseX < x + row.x + width && hand.mouseY >= y + row.y && hand.mouseY < y + row.y + height
            onOverChanged: hand.shape = over ? shape : "arrow"
            Rectangle { anchors.fill: parent; radius: tray.ui.d(18); color: thing.over ? tray.ui.g2 : "transparent"; border { width: 1; color: tray.ui.rim } Behavior on color { ColorAnimation { duration: Tokens.fast } } }
            Column {
                anchors.centerIn: parent
                spacing: tray.ui.d(8)
                opacity: 0.7
                Sym { anchors.horizontalCenter: parent.horizontalCenter; ui: tray.ui; size: 26; text: thing.icon }
                Label { anchors.horizontalCenter: parent.horizontalCenter; ui: tray.ui; weight: Font.DemiBold; text: thing.name }
            }
        }
        Row {
            id: row
            anchors.centerIn: parent
            spacing: tray.ui.d(14)
            Thing { shape: "hand"; name: "A link"; icon: "link" }
            Thing { shape: "text"; name: "Text"; icon: "text_fields" }
            Thing { shape: "grab"; name: "To drag"; icon: "drag_pan" }
            Thing { shape: "resize"; name: "An edge"; icon: "arrow_range" }
            Thing { shape: "busy"; name: "Waiting"; icon: "hourglass_empty" }
        }
        Rectangle {                             // a click
            id: wave
            width: tray.ui.d(56); height: width; radius: width / 2
            color: "transparent"
            border { width: tray.ui.d(2); color: tray.ui.pal.primary }
            opacity: 0
            ParallelAnimation {
                id: click
                NumberAnimation { target: wave; property: "scale"; from: 0.2; to: 1.3; duration: tray.ui.ms(560); easing.type: Easing.OutCubic }
                NumberAnimation { target: wave; property: "opacity"; from: 0.9; to: 0; duration: tray.ui.ms(560); easing.type: Easing.OutQuad }
            }
        }
        MouseArea {
            id: hand
            anchors.fill: parent
            hoverEnabled: true
            property string shape: "arrow"
            cursorShape: picture.status === Image.Ready ? Qt.BlankCursor : Qt.ArrowCursor
            onPressed: event => { wave.x = event.x - wave.width / 2; wave.y = event.y - wave.height / 2; click.restart() }
            // shaken: it went back and forth, fast
            property real last: 0
            property int way: 0
            property int turns: 0
            property real big: 1
            Behavior on big { NumberAnimation { duration: tray.ui.ms(220); easing.type: Easing.OutCubic } }
            Timer { id: calm; interval: 320; onTriggered: { hand.turns = 0; hand.big = 1 } }
            onPositionChanged: event => {
                const by = event.x - hand.last
                hand.last = event.x
                if (Math.abs(by) < 6) return
                if (Math.sign(by) !== hand.way) { hand.way = Math.sign(by); hand.turns++ }
                if (hand.turns > 4 && tray.c.get("pointer.shake")) hand.big = 3
                calm.restart()
            }
        }
        Image {
            id: picture
            readonly property var it: tray.of[hand.shape] || tray.of.arrow || null
            readonly property real size: tray.size * hand.big
            visible: hand.containsMouse && status === Image.Ready
            width: it ? it.w * size : 0; height: it ? it.h * size : 0
            x: it ? hand.mouseX - it.x * size : 0; y: it ? hand.mouseY - it.y * size : 0      // (it points with that spot of it)
            source: it ? "file://" + (it.large || it.file) : ""
            smooth: true
            mipmap: true
        }
    }
}
