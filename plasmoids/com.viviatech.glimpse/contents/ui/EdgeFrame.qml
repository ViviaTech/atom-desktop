import QtQuick

// An edge of the screen, drawn as if it were the top one: what's in here has x along the edge and y into the screen, and
// shows at the edge it's on (`edge`: top | bottom | left | right), filling the window it's put in. The left and the bottom
// are the top one mirrored, the right one is it turned. What has to be read the right way up goes in an Upright.
Item {
    id: frame
    property string edge: "top"
    readonly property bool sideways: edge === "left" || edge === "right"
    width: !parent ? 0 : sideways ? parent.height : parent.width
    height: !parent ? 0 : sideways ? parent.width : parent.height
    transform: Matrix4x4 {
        matrix: frame.edge === "bottom" ? Qt.matrix4x4(1, 0, 0, 0, 0, -1, 0, frame.height, 0, 0, 1, 0, 0, 0, 0, 1)
              : frame.edge === "left" ? Qt.matrix4x4(0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
              : frame.edge === "right" ? Qt.matrix4x4(0, -1, 0, frame.height, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)
              : Qt.matrix4x4()
    }
}
