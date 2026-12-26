import QtQuick
import org.kde.kirigami as Kirigami
import Rice
import "announce.js" as Say

// What the volume and brightness pop-up says (`n`: announce.js): an icon, and a bar or a few words. As big as it's made; words say how wide they'd be.
Item {
    id: line
    required property RicePalette pal
    required property var n
    property real ui: 1
    property bool number: false
    readonly property bool bar: n.value >= 0
    function u(v) { return Math.round(v * line.ui) }
    implicitWidth: bar ? u(302) : Math.min(u(520), says.implicitWidth + sign.width + u(12))
    implicitHeight: u(bar && n.name ? 38 : 26)

    Item {
        id: sign
        anchors.verticalCenter: parent.verticalCenter
        width: line.u(26); height: width
        Kirigami.Icon { id: own; anchors.fill: parent; visible: !!line.n.app && valid; source: line.n.app; fallback: "dialog-information"; color: line.pal.fg }
        Text { anchors.centerIn: parent; visible: !own.visible; text: line.n.icon; color: line.pal.fg; font { family: Tokens.font.icons; pixelSize: line.u(26) } }
    }
    // ---- a level ----
    Item {
        visible: line.bar
        anchors { left: sign.right; leftMargin: line.u(16); right: parent.right; top: parent.top; bottom: parent.bottom }
        Text {
            id: name
            visible: !!line.n.name
            width: parent.width
            text: line.n.name
            textFormat: Text.PlainText
            color: line.pal.fgDim
            elide: Text.ElideRight
            font { family: Tokens.font.ui; weight: Font.DemiBold; pixelSize: line.u(12) }
        }
        Rectangle {
            id: track
            readonly property real mark: Say.mark(line.n)
            y: name.visible ? parent.height - height - line.u(2) : Math.round((parent.height - height) / 2)
            width: parent.width - (number.visible ? number.width + line.u(12) : 0)
            height: line.u(12)
            radius: height / 2
            color: C.alpha(line.pal.fg, 0.14)
            Rectangle {
                readonly property real along: line.bar ? Say.along(line.n) : 0
                width: along > 0 ? Math.max(height, parent.width * along) : 0
                height: parent.height
                radius: height / 2
                color: C.mix(line.pal.fg, line.pal.primary, 0.12)
                Behavior on width { NumberAnimation { duration: Tokens.ms(160); easing.type: Easing.OutCubic } }
            }
            Rectangle { visible: track.mark > 0; x: Math.round(parent.width * track.mark); width: Math.max(1, line.u(2)); height: parent.height; color: C.alpha(line.pal.surfaceLowest, 0.7) }     // 100 %
        }
        Text {
            id: number
            visible: line.number
            anchors { right: parent.right; verticalCenter: track.verticalCenter }
            width: line.u(34)
            horizontalAlignment: Text.AlignRight
            text: Math.round(line.n.value)
            color: line.pal.fg
            font { family: Tokens.font.display; weight: Font.DemiBold; pixelSize: line.u(17); features: { "tnum": 1 } }
        }
    }
    // ---- or words ----
    Text {
        id: says
        visible: !line.bar
        anchors { left: sign.right; leftMargin: line.u(12); right: parent.right; verticalCenter: parent.verticalCenter }
        text: line.n.text
        textFormat: Text.PlainText
        color: line.pal.fg
        elide: Text.ElideRight
        font { family: Tokens.font.ui; weight: Font.DemiBold; pixelSize: line.u(15) }
    }
}
