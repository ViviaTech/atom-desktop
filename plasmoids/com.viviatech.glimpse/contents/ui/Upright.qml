import QtQuick

// Something in an EdgeFrame that is read (an icon, words, a picture): it stands where the frame has it and stays the right
// way up. wide, high: its size as it's read; its own width and height are along the edge and into the screen.
Item {
    id: up
    property string edge: "top"
    property real wide: 0
    property real high: 0
    readonly property bool sideways: edge === "left" || edge === "right"
    default property alias content: inner.data
    width: sideways ? high : wide
    height: sideways ? wide : high
    Item {
        id: inner
        width: up.wide
        height: up.high
        transform: Matrix4x4 {
            matrix: up.edge === "bottom" ? Qt.matrix4x4(1, 0, 0, 0, 0, -1, 0, up.high, 0, 0, 1, 0, 0, 0, 0, 1)
                  : up.edge === "left" ? Qt.matrix4x4(0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
                  : up.edge === "right" ? Qt.matrix4x4(0, 1, 0, 0, -1, 0, 0, up.wide, 0, 0, 1, 0, 0, 0, 0, 1)
                  : Qt.matrix4x4()
        }
    }
}
