import QtQuick

// What comes up from below once the picture has stood still (the shelf under it), and is gone at once when it's no longer wanted: `at`, 0 to 1.
Item {
    id: rise
    required property Ui ui
    property bool up: false
    property real at: 0
    onUpChanged: rise.go()
    Component.onCompleted: rise.go()
    function go() {
        come.stop()
        leave.stop()
        if (rise.up) come.start()
        else if (rise.at > 0) leave.start()
    }
    SequentialAnimation {
        id: come
        PauseAnimation { duration: rise.ui.ms(240) }
        Glide { ui: rise.ui; target: rise; property: "at"; to: 1 }
    }
    NumberAnimation { id: leave; target: rise; property: "at"; to: 0; duration: rise.ui.ms(160); easing.type: Easing.OutQuad }
}
