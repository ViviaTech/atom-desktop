import QtQuick

// One digit of the time in its own cell: a new one rises into place as the old one sinks and goes.
Item {
    id: digit
    property string value: ""
    property real size: 100
    property int weight: Font.Bold
    property real cap: 0.727            // the digits' height, of the font size (Inter Display's)
    property bool still: false
    property string old: ""
    property string shown: ""
    property real turn: 1               // 0: the old one stands there, 1: the new one does
    Component.onCompleted: shown = value
    onValueChanged: {
        if (shown === "" || still) { shown = value; return }
        old = shown
        shown = value
        anim.restart()
    }
    NumberAnimation { id: anim; target: digit; property: "turn"; from: 0; to: 1; duration: 1100; easing.type: Easing.InOutCubic }
    component Glyph: Text {
        width: parent.width
        y: digit.height - baselineOffset
        horizontalAlignment: Text.AlignHCenter
        color: "#ffffff"
        font { family: "Inter Display"; pixelSize: Math.max(1, digit.size); weight: digit.weight; features: ({ "tnum": 1 }) }
        renderType: Text.CurveRendering
    }
    Glyph {
        text: digit.old
        visible: digit.turn < 1
        opacity: 1 - Math.min(1, digit.turn * 1.35)
        transform: Translate { y: digit.size * 0.10 * digit.turn }
    }
    Glyph {
        text: digit.shown
        opacity: Math.max(0, Math.min(1, digit.turn * 1.45 - 0.35))
        transform: Translate { y: digit.size * 0.10 * (1 - digit.turn) }
    }
}
