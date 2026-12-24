import QtQuick
import Rice

// The caption's big name (Hubot Sans, wide): as big as one line allows, down to the size where it takes two. The size is
// worked out here, not by fontSizeMode: HorizontalFit keeps the height of the lines it would have had at full size (a gap
// under every name it shrank).
Text {
    id: name
    required property var cap               // the Caption (its measure and its palette)
    property real size: 88                  // design px
    property real least: 40
    readonly property int full: Math.max(24, Math.round(cap.d(size)))
    TextMetrics { id: tm; text: name.text; font.family: name.font.family; font.variableAxes: name.font.variableAxes; font.pixelSize: name.full }
    color: cap.rice.fg
    wrapMode: Text.Wrap
    maximumLineCount: 2
    elide: Text.ElideRight
    lineHeight: 1.02
    font.pixelSize: Math.max(18, Math.round(cap.d(least)), Math.min(full, Math.floor(full * width * 0.97 / Math.max(1, tm.advanceWidth))))
    font.family: cap.stage.wideFamily
    font.variableAxes: cap.stage.wide(125, 680)
    font.letterSpacing: -cap.d(0.8)
}
