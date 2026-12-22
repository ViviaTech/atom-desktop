import QtQuick
import QtQuick.Effects
import Atom
import Rice

// A section's body on a LensPage: it scrolls when it's taller than its place, its content fading out where there's more,
// with room round it for the lens. The keys keep the focus in sight (show), the wheel eases it (wheel). The page
// names it as its `body`.
Item {
    id: lb
    required property LensPage page
    property alias sourceComponent: loader.sourceComponent
    property alias loaded: loader.active
    readonly property alias item: loader.item
    property real contentRoom: 0            // the content's width
    signal ready()                          // a section came in
    readonly property real pad: page.cd(20)
    width: contentRoom + 2 * pad
    clip: true

    readonly property real toGo: glide.running ? glide.to - flick.contentY : 0      // what an easing scroll has left
    function holds(f) { let p = f; while (p) { if (p === flick.contentItem) return true; p = p.parent } return false }
    function toTop() { glide.stop(); flick.contentY = 0 }
    function glideTo(y) {
        const to = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), y))
        if (Math.abs(to - flick.contentY) < 1) { glide.stop(); return }
        glide.stop(); glide.from = flick.contentY; glide.to = to; glide.start()
    }
    function show(f) {
        if (!holds(f) || flick.height <= 0) return
        const p = f.mapToItem(flick.contentItem, 0, 0), m = page.cd(32), now = flick.contentY + toGo
        if (p.y - m < now) glideTo(p.y - m)
        else if (p.y + f.height + m > now + flick.height) glideTo(p.y + f.height + m - flick.height)
    }
    function wheel(dy) { if (flick.contentHeight > flick.height) glideTo(flick.contentY + toGo - dy) }

    readonly property bool overflows: flick.contentHeight > flick.height + 1
    // The fade's layers switch one event-loop turn AFTER the overflow does. `overflows` flips inside a geometry
    // notification (a section's Loader completing); toggling layer.enabled right there deletes the layer's
    // ShaderEffectSource while Qt still walks its copy of the item's listeners -> SEGV.
    property bool fade: false
    function syncFade() { if (fade !== overflows) fade = overflows }
    onOverflowsChanged: Qt.callLater(syncFade)
    Component.onCompleted: Qt.callLater(syncFade)
    layer.enabled: fade
    layer.effect: MultiEffect { maskEnabled: true; maskSource: shade; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
    Rectangle {
        id: shade
        anchors.fill: parent
        visible: false
        layer.enabled: lb.fade
        gradient: Gradient {
            GradientStop { position: 0; color: flick.contentY > 1 ? "transparent" : "black" }
            GradientStop { position: Math.min(0.15, lb.page.cd(18) / Math.max(1, lb.height)); color: "black" }
            GradientStop { position: Math.max(0.82, 1 - lb.page.cd(44) / Math.max(1, lb.height)); color: "black" }
            GradientStop { position: 1; color: flick.contentY + flick.height < flick.contentHeight - 1 ? "transparent" : "black" }
        }
    }
    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: loader.item ? loader.item.implicitHeight + lb.page.cd(40) : 0
        boundsBehavior: Flickable.StopAtBounds
        onContentYChanged: if (lb.page.focused && lb.holds(lb.page.focused)) lb.page.relens()     // (in the same frame: it rides with the body)
        onContentHeightChanged: lb.page.relensSoon()        // (the layout moved under the focus: text came in)
        Loader {
            id: loader
            x: lb.pad
            y: lb.page.cd(10)
            width: lb.contentRoom
            onLoaded: { lb.toTop(); lb.page.relensSoon(); lb.ready() }
        }
    }
    NumberAnimation { id: glide; target: flick; property: "contentY"; duration: Tokens.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
}
