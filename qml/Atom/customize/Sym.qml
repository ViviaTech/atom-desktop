import QtQuick
import Rice

// A symbol of the page's symbol font.
Text {
    required property Ui ui
    property real size: 21
    color: ui.ink
    font { family: Tokens.font.icons; pixelSize: ui.d(size); variableAxes: ({ "FILL": 0, "wght": 400 }) }
    textFormat: Text.PlainText
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
}
