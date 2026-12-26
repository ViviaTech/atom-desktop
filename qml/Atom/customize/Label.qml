import QtQuick
import Rice

// Words on the page: `wide` for titles, `dim` for what stands beside them.
Text {
    required property Ui ui
    property real size: 15                      // (in the page's own measure)
    property int weight: Font.Medium
    property bool wide: false
    property bool dim: false
    color: dim ? ui.dim : ui.ink
    font { family: wide ? ui.wide : Tokens.font.ui; pixelSize: Math.max(9, ui.d(size)); weight: wide ? Font.Normal : weight; variableAxes: wide ? ({ "wdth": 112, "wght": weight }) : ({}) }
    textFormat: Text.PlainText
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
}
