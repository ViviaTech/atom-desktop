import QtQuick
import Rice
import "announce.js" as Say

// The volume and brightness pop-up's plate on one screen, in the panels' material: it rises into place while Announce has something to say there,
// sinks back, and says when it's `gone`. It stands in a window of its own (AnnounceWindow), or on the Customize page while that covers the screen.
Item {
    id: plate
    required property string screenName
    required property size screenSize
    required property RicePalette pal
    property bool live: false                   // KWin draws the liquid glass (Glass)
    readonly property real ui: pal.uiScale
    function u(v) { return Math.round(v * plate.ui) }
    signal gone()

    readonly property string place: Announce.place
    readonly property bool wanted: Announce.up && Announce.screen === screenName
    readonly property var spot: Say.stand(place, screenSize.width, screenSize.height, width, height, u)         // where it belongs on the screen
    readonly property var blurShape: glass.blurs && !glass.liveActive && p > 0.5 ? { x: x + slide.x, y: y + slide.y, width: width, height: height, radius: glass.radius } : null

    property real p: 0                          // 0: gone, 1: here
    Component.onCompleted: if (wanted) come.restart()
    onWantedChanged: { if (wanted) { go.stop(); come.restart() } else { come.stop(); go.restart() } }
    NumberAnimation { id: come; target: plate; property: "p"; to: 1; duration: Tokens.ms(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
    NumberAnimation { id: go; target: plate; property: "p"; to: 0; duration: Tokens.ms(260); easing.type: Easing.InOutQuad; onFinished: plate.gone() }

    width: line.implicitWidth + u(38)
    height: line.implicitHeight + u(28)
    opacity: p
    visible: p > 0
    transform: Translate {
        id: slide
        readonly property real far: plate.u(14) * (1 - plate.p)
        x: plate.place === "side" ? far : 0
        y: plate.place === "side" ? 0 : plate.place === "top" ? -far : far
    }
    Glass {
        id: glass
        anchors.fill: parent
        radius: plate.u(18)
        fill: plate.pal.light ? Tokens.neutral.light : Tokens.neutral.dark
        fillAlpha: plate.pal.light ? 0.86 : 0.8
        rimA: plate.pal.primary
        rimB: plate.pal.tertiary
        material: Prefs.material(plate.pal, "panels")
        area: "panels"
        pal: plate.pal
        live: plate.live
        screenSize: plate.screenSize
        screenPos: Qt.point(plate.spot.x + slide.x, plate.spot.y + slide.y)
    }
    AnnounceLine {
        id: line
        anchors { fill: parent; leftMargin: plate.u(18); rightMargin: plate.u(20); topMargin: plate.u(14); bottomMargin: plate.u(14) }
        pal: plate.pal; ui: plate.ui; number: Announce.number
        n: Announce.now || Say.words("", "", "")
    }
}
