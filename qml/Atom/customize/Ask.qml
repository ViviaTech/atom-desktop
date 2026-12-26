import QtQuick
import Atom
import Rice
import "../panels/parts"

// The page asks for a name: what it's for, a line to type it in, and the button that does it (page.ask({ name, line, hint, start, most: how long it may be, act, done })).
// Enter does it, Esc or a press beside it leaves it.
Item {
    id: ask
    required property Ui ui
    property var it: null
    readonly property bool open: ask.it !== null
    signal shut()

    function show(what) { ask.last = what; ask.it = what; line.text = what.start || ""; line.activate() }
    function hide() { if (!ask.open) return; ask.it = null; ask.shut() }
    function give() {
        const f = ask.it ? ask.it.done : null, v = line.text.trim()
        if (!f || !v) return
        ask.hide()
        f(v)
    }
    property var last: ({})                     // (what it says while it goes)
    visible: plate.opacity > 0
    Rectangle { anchors.fill: parent; color: C.alpha(ask.ui.pal.surfaceLowest, 0.5); opacity: plate.opacity }
    MouseArea { anchors.fill: parent; enabled: ask.open; hoverEnabled: true; onClicked: ask.hide(); onWheel: event => event.accepted = true }
    Rectangle {
        id: plate
        width: ask.ui.d(480)
        height: inside.height + ask.ui.d(52)
        anchors.horizontalCenter: parent.horizontalCenter
        y: (parent.height - height) * 0.4 + ask.ui.d(ask.open ? 0 : 12)
        radius: ask.ui.d(28)
        color: C.mix(ask.ui.pal.surfaceLowest, ask.ui.pal.surfaceHigh, 0.35)
        border { width: 1; color: ask.ui.rim }
        opacity: ask.open ? 1 : 0
        enabled: ask.open
        Behavior on opacity { NumberAnimation { duration: Tokens.base } }
        Behavior on y { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent }
        Column {
            id: inside
            x: ask.ui.d(26); y: x
            width: parent.width - 2 * x
            spacing: ask.ui.d(14)
            Label { ui: ask.ui; wide: true; size: 24; weight: 620; text: ask.last.name || "" }
            Label { visible: text !== ""; ui: ask.ui; dim: true; width: parent.width; wrapMode: Text.Wrap; text: ask.last.line || "" }
            Field {
                id: line
                width: parent.width
                pal: ask.ui.pal
                ui: ask.ui.k * 1.25
                placeholder: ask.last.hint || ""
                most: ask.last.most || 60
                onEntered: ask.give()
                onCancelled: ask.hide()
                onGaveKeys: event => Qt.callLater(() => { if (ask.open) line.activate() })
            }
            Row {
                anchors.right: parent.right
                spacing: ask.ui.d(8)
                PushChip { ui: ask.ui; quiet: true; focusStop: false; text: "Cancel"; line: "Leave it."; onPressed: ask.hide() }
                PushChip { ui: ask.ui; strong: true; focusStop: false; enabled: line.text.trim() !== ""; text: ask.last.act || "Keep it"; onPressed: ask.give() }
            }
        }
    }
}
