import QtQuick

// How things come and go on this page: off at once, then ever slower, `of` ms at the page's own speed (the picture itself: stage.js glide()).
NumberAnimation {
    required property Ui ui
    property int of: 520
    duration: ui.ms(of)
    easing.type: Easing.BezierSpline
    easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1]
}
