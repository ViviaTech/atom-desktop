import QtQuick
import QtQuick.Shapes

// A dashed line round something.
Shape {
    id: dash
    property real radius: 12
    property color color: "white"
    property real line: 2
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeColor: dash.color
        strokeWidth: dash.line
        fillColor: "transparent"
        strokeStyle: ShapePath.DashLine
        dashPattern: [4, 4]
        capStyle: ShapePath.RoundCap
        PathRectangle { width: dash.width; height: dash.height; radius: dash.radius }
    }
}
