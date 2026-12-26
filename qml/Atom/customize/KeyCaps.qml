pragma ComponentBehavior: Bound
import QtQuick
import Rice

// A shortcut, as the keys to press: "Meta+Shift+P".
Row {
    id: caps
    required property Ui ui
    property string keys: ""
    spacing: caps.ui.d(5)
    Repeater {
        model: caps.keys ? caps.keys.replace(/\+\+$/, "+Plus").split("+") : []
        Rectangle {
            required property string modelData
            width: Math.max(height, cap.implicitWidth + caps.ui.d(14)); height: caps.ui.d(27); radius: caps.ui.d(8)
            color: caps.ui.g2
            border { width: 1; color: caps.ui.rim }
            Label { id: cap; anchors.centerIn: parent; ui: caps.ui; size: 14; weight: Font.DemiBold; text: parent.modelData === "Meta" ? "Super" : parent.modelData }
        }
    }
}
