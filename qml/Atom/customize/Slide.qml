import QtQuick
import Rice

// A slider: a wide track that fills. Drag or click anywhere on it, the wheel while it has the keys, Left and Right. `usual`: the mark where
// Atom has it, which it holds on to a little.
Item {
    id: sl
    required property Ui ui
    property string label: ""
    property string line: ""
    property string now: ""
    property real lo: 0
    property real hi: 1
    property real step: 0.05
    property real value: 0
    property var usual: undefined
    property color fill: ui.lens
    property Component track: null              // drawn under it, in place of the fill (a colour's)
    signal moved(real v)

    readonly property real at: Math.max(0, Math.min(1, (sl.value - sl.lo) / Math.max(1e-6, sl.hi - sl.lo)))
    readonly property real mark: sl.usual === undefined ? -1 : (sl.usual - sl.lo) / Math.max(1e-6, sl.hi - sl.lo)
    implicitHeight: ui.d(43)
    property bool focusStop: visible && enabled
    property string stopKind: "level"
    readonly property string stopLabel: sl.label
    property real radius: ui.d(15)
    property real ringGap: 4
    function put(v) {
        v = Math.max(sl.lo, Math.min(sl.hi, Math.round((v - sl.lo) / sl.step) * sl.step + sl.lo))
        sl.moved(Math.round(v * 1e4) / 1e4)
    }
    function menu() { sl.ui.asked(sl) }
    function stepBy(n) { sl.put(sl.value + n * Math.max(sl.step, (sl.hi - sl.lo) / 40)) }
    Accessible.role: Accessible.Slider
    Accessible.name: sl.label
    Accessible.description: sl.now + (sl.line ? ". " + sl.line : "")
    Accessible.onIncreaseAction: sl.stepBy(1)
    Accessible.onDecreaseAction: sl.stepBy(-1)
    readonly property bool lit: mouse.containsMouse || mouse.pressed || (ui.keyed && ui.focused === sl)

    Rectangle {
        id: plate
        anchors.fill: parent
        radius: sl.radius
        color: sl.lit ? ui.g2 : ui.g1
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
    }
    Loader { anchors.fill: parent; sourceComponent: sl.track }
    Rectangle {
        id: full
        visible: !sl.track
        width: Math.max(sl.ui.d(14), sl.at * parent.width)
        height: parent.height
        topLeftRadius: sl.radius; bottomLeftRadius: sl.radius
        readonly property real end: Math.max(sl.ui.d(4), sl.radius - (parent.width - width))
        topRightRadius: end; bottomRightRadius: end
        color: sl.lit ? sl.fill : C.alpha(sl.fill, 0.86)
        Behavior on width { enabled: !mouse.pressed; NumberAnimation { duration: Tokens.fast; easing.type: Easing.OutCubic } }
    }
    Rectangle { visible: sl.mark > 0.02 && sl.mark < 0.98 && Math.abs(sl.mark - sl.at) > 0.03; x: sl.mark * parent.width - width / 2; anchors.verticalCenter: parent.verticalCenter; width: sl.ui.d(2); height: sl.ui.d(9); radius: 1; color: sl.mark < sl.at && !sl.track ? C.alpha(sl.ui.lensInk, 0.5) : C.alpha(sl.ui.ink, 0.4) }
    Rectangle {
        x: Math.max(sl.ui.d(7), Math.min(parent.width - sl.ui.d(10), sl.at * parent.width - sl.ui.d(sl.track ? 2 : 8)))
        anchors.verticalCenter: parent.verticalCenter
        width: sl.ui.d(sl.track ? 5 : 3); height: sl.ui.d(sl.track ? 31 : 19); radius: width / 2
        color: sl.track ? "#ffffff" : C.alpha(sl.ui.lensInk, 0.62)
        border { width: sl.track ? 1 : 0; color: Qt.rgba(0, 0, 0, 0.4) }
        Behavior on x { enabled: !mouse.pressed; NumberAnimation { duration: Tokens.fast; easing.type: Easing.OutCubic } }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        function to(x) {
            let k = Math.max(0, Math.min(1, x / Math.max(1, width)))
            if (sl.mark >= 0 && Math.abs(k - sl.mark) * width < sl.ui.d(7)) k = sl.mark
            sl.put(sl.lo + k * (sl.hi - sl.lo))
        }
        onPressed: event => { if (event.button === Qt.LeftButton) to(event.x) }
        onPositionChanged: event => { if (pressedButtons & Qt.LeftButton) to(event.x) }
        onClicked: event => { if (event.button === Qt.RightButton) sl.menu() }
        onContainsMouseChanged: { if (containsMouse) sl.ui.over = sl; else if (sl.ui.over === sl) sl.ui.over = null }
    }
    Component.onDestruction: { if (ui.over === sl) ui.over = null; if (ui.focused === sl) ui.focused = null }
}
