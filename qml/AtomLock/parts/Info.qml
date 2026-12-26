import QtQuick
import QtQuick.Effects

// The date, spaced out, and the weather under it; on the desktop also what's playing, and a module's message.
Column {
    id: info
    required property var face
    property color ink: face.ink
    property real size: 22 * face.u
    property real lean: centred ? 0.5 : toRight ? 1 : 0     // the side its rows go by: 0 the left, 0.5 the middle, 1 the right
    property bool toRight: false                            // (as a face made for Atom 2.0's betas says it)
    property bool centred: false
    readonly property int side: lean === 1 ? Text.AlignRight : lean ? Text.AlignHCenter : Text.AlignLeft
    // the most room it takes: three rows, the last one of two lines
    readonly property real most: size * 6.3
    property bool shaded: false             // (nothing behind it helps it read: a soft shadow of its own)
    spacing: size * 0.72
    layer.enabled: shaded
    layer.effect: MultiEffect {
        shadowEnabled: true
        shadowColor: Qt.colorEqual(info.ink, info.face.inkFor("dark")) ? "#ffffff" : "#02080c"
        shadowOpacity: 0.55
        shadowBlur: 1
        blurMax: Math.round(20 * info.face.u)
    }
    Text {
        width: info.width
        horizontalAlignment: info.side
        visible: text !== ""
        text: info.face.date.toUpperCase()
        color: info.ink
        opacity: 0.82
        font { family: "Inter Variable"; pixelSize: info.size; weight: Font.DemiBold; letterSpacing: info.size * 0.2 }
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 8
    }
    Text {
        width: info.width
        horizontalAlignment: info.side
        visible: text !== ""
        text: info.face.line
        color: info.ink
        opacity: 0.8
        elide: Text.ElideRight
        font { family: "Inter Variable"; pixelSize: info.size; weight: Font.Medium }
    }
    Text {
        id: message
        width: info.width
        horizontalAlignment: info.side
        visible: text !== ""
        text: info.face.notice ? info.face.notice.text || "" : ""
        color: info.face.notice && info.face.notice.color ? info.face.notice.color : info.ink
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
        font { family: "Inter Variable"; pixelSize: info.size; weight: Font.DemiBold }
    }
    Component.onCompleted: face.noticeItem = message
}
