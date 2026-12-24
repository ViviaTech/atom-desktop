import QtQuick
import Rice

// The caption's first line: where you are ("All apps  7 of 94  B"), the place in the full colour, the rest quieter.
Flow {
    id: line
    required property var cap               // the Caption (its measure and its palette)
    property var words: []
    spacing: cap.d(10)
    Repeater {
        model: line.words
        Item {
            id: word
            required property var modelData
            required property int index
            TextMetrics {
                id: tm
                text: String(word.modelData)
                font.family: Tokens.font.ui
                font.weight: word.index === 0 ? Font.DemiBold : Font.Medium
                font.pixelSize: Math.max(12, line.cap.d(16))
            }
            width: Math.min(line.width, Math.ceil(tm.advanceWidth) + 2)
            height: txt.implicitHeight
            Text {
                id: txt
                width: parent.width
                text: tm.text
                elide: Text.ElideRight
                color: word.index === 0 ? line.cap.rice.fg : line.cap.rice.fgDim
                style: line.cap.rice.light ? Text.Raised : Text.Normal
                styleColor: C.alpha(line.cap.rice.surfaceLowest, 0.85)
                font: tm.font
            }
        }
    }
}
