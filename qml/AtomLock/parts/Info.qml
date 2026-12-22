import QtQuick

// The date, spaced out, and the weather under it.
Column {
    id: info
    required property var face
    property color ink: face.ink
    property bool toRight: false
    property real size: 22 * face.u
    property bool centred: false
    readonly property int side: centred ? Text.AlignHCenter : toRight ? Text.AlignRight : Text.AlignLeft
    spacing: size * 0.72
    Text {
        width: info.width
        horizontalAlignment: info.side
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
        text: info.face.sky
        color: info.ink
        opacity: 0.8
        font { family: "Inter Variable"; pixelSize: info.size; weight: Font.Medium }
    }
}
