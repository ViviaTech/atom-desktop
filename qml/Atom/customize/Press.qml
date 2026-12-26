import QtQuick
import Rice

// Anything on the page that can be pressed, with the pointer, the keys (panels/parts/Walker.qml) or a screen reader. What it looks like
// is its children's; `line` says what it does, at the bottom of the page.
Item {
    id: press
    required property Ui ui
    property string label: ""
    property string line: ""
    property bool on: false                     // the one chosen
    property real radius: ui.d(14)              // (the focus ring's)
    readonly property bool hovered: mouse.containsMouse
    readonly property bool held: mouse.pressed
    readonly property bool lit: press.hovered || (ui.keyed && ui.focused === press)
    property alias cursor: mouse.cursorShape
    property alias buttons: mouse.acceptedButtons
    signal pressed()
    signal asked()                              // the right button, the Menu key
    property bool menus: true                   // what it asks for then is its row's menu (Page.rowMenu)
    onAsked: if (press.menus) press.ui.asked(press)
    property bool drags: false                  // it can be picked up: lifted, then moved until it's dropped (in the window's coordinates)
    signal lifted(point at)
    signal moved(point at)
    signal dropped(point at)
    signal kept()                               // (it was taken out of the hand: nothing is dropped)
    property bool grips: false                  // the keys can pick it up too (KeyHand.qml)
    signal gripped()

    property bool focusStop: press.visible && press.enabled
    property string stopKind: "button"
    property string stopLabel: press.label
    property real ringGap: 4
    property real stopLead: 0                   // buttons of its own on it: where the first begins (Right goes on to them)
    function activate() { press.pressed() }
    function menu() { press.asked() }
    function grip() { press.gripped() }

    Accessible.role: Accessible.Button
    Accessible.name: press.label
    Accessible.description: press.line
    Accessible.onPressAction: press.pressed()

    MouseArea {
        id: mouse
        anchors.fill: parent
        z: -1
        enabled: press.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        preventStealing: press.drags
        property point from: Qt.point(0, 0)
        property bool off: false
        onPressed: event => { mouse.from = Qt.point(event.x, event.y); mouse.off = false }
        onPositionChanged: event => {
            if (!press.drags || !(mouse.pressedButtons & Qt.LeftButton)) return
            const at = mouse.mapToItem(null, event.x, event.y)
            if (!mouse.off && Math.hypot(event.x - mouse.from.x, event.y - mouse.from.y) > press.ui.d(9)) { mouse.off = true; press.lifted(at) }
            else if (mouse.off) press.moved(at)
        }
        onReleased: event => { if (mouse.off) press.dropped(mouse.mapToItem(null, event.x, event.y)) }
        onCanceled: { if (mouse.off) press.kept(); mouse.off = false }
        onClicked: event => { if (mouse.off) mouse.off = false; else if (event.button === Qt.RightButton) press.asked(); else press.pressed() }
        onContainsMouseChanged: {
            if (containsMouse) press.ui.over = press
            else if (press.ui.over === press) press.ui.over = null
        }
    }
    Component.onDestruction: { if (press.ui.over === press) press.ui.over = null; if (press.ui.focused === press) press.ui.focused = null }
}
