import QtQuick
import QtQuick.Shapes

// A cup, `full` (0-1) of water.
Item {
    id: cup
    property real full: 0
    property color ink
    property color water
    readonly property real line: Math.max(1, width / 10)
    implicitWidth: 14
    implicitHeight: 18
    Behavior on full { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }

    // how far in its side is at height y (it's narrower at its foot)
    function side(y) { return line / 2 + width * 0.16 * y / height }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            id: water
            readonly property real top: cup.height - cup.line - (cup.height - 2 * cup.line) * Math.min(1, cup.full)
            strokeWidth: -1
            fillColor: cup.full > 0 ? cup.water : "transparent"
            startX: cup.side(top); startY: top
            PathLine { x: cup.side(cup.height); y: cup.height - cup.line }
            PathLine { x: cup.width - cup.side(cup.height); y: cup.height - cup.line }
            PathLine { x: cup.width - cup.side(water.top); y: water.top }
        }
        ShapePath {
            strokeWidth: cup.line
            strokeColor: cup.ink
            fillColor: "transparent"
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            startX: cup.side(0); startY: cup.line / 2
            PathLine { x: cup.side(cup.height); y: cup.height - cup.line / 2 }
            PathLine { x: cup.width - cup.side(cup.height); y: cup.height - cup.line / 2 }
            PathLine { x: cup.width - cup.side(0); y: cup.line / 2 }
        }
    }
}
