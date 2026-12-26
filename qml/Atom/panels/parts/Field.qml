import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Rice
import "walk.js" as Walk

// A line to type in, in a panel (a network's password, its name). Enter says `entered`, Esc `cancelled`; Up, Down and Tab walk on
// from here (`gaveKeys`). The panel around it has its keys back after any of them (takeKeys()), unless another line has them by
// then. `secret`: dots, with an eye to show them. `keeps`: what's
// there is gone on with, not typed over (an answer half written).
Rectangle {
    id: fd
    required property RicePalette pal
    property real ui: 1
    property string placeholder: ""
    property string label: fd.placeholder           // what it's called
    property bool secret: false
    property bool shown: false
    property bool keeps: false
    property alias text: input.text
    property alias most: input.maximumLength        // how many letters it takes
    property alias typing: input.activeFocus
    signal entered()
    signal cancelled()
    signal gaveKeys(var event)
    signal edited()
    function u(n) { return Math.round(n * ui) }
    readonly property bool focusStop: visible && opacity > 0.5
    readonly property string stopKind: "field"
    readonly property string stopLabel: fd.label
    function activate() {
        input.forceActiveFocus()
        if (keeps) input.cursorPosition = input.length
        else input.selectAll()      // (what's there, tried once, goes with the next letter)
    }
    function menu() { if (fd.secret) fd.shown = !fd.shown }
    function leave(event) {
        const panel = Walk.keeper(fd), now = fd.Window.activeFocusItem
        if (panel && !(now && now.parent && now.parent.stopKind === "field")) panel.takeKeys(event)
    }

    onVisibleChanged: {         // (it goes while it's being typed in: the panel has its keys back)
        if (visible || !input.activeFocus) return
        input.focus = false
        const panel = Walk.keeper(fd)
        if (panel) panel.forceActiveFocus()
    }

    Layout.fillWidth: true
    implicitHeight: u(38)
    radius: height / 2
    color: C.alpha(pal.fg, 0.07)
    border.width: 1
    border.color: input.activeFocus ? C.alpha(pal.primary, 0.8) : C.alpha(pal.edge, Tokens.alpha.outline)
    TextInput {
        id: input
        Accessible.name: fd.label
        anchors { left: parent.left; leftMargin: fd.u(16); right: eye.left; rightMargin: fd.u(6); top: parent.top; bottom: parent.bottom }
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        color: fd.pal.fg
        selectionColor: C.alpha(fd.pal.primary, 0.5)
        selectedTextColor: fd.pal.fg
        selectByMouse: true
        echoMode: fd.secret && !fd.shown ? TextInput.Password : TextInput.Normal
        inputMethodHints: fd.secret ? Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase : Qt.ImhNoPredictiveText
        font.family: Tokens.font.ui
        font.pixelSize: fd.u(13)
        onTextEdited: fd.edited()
        Keys.onPressed: event => {
            const k = event.key
            if (k === Qt.Key_Return || k === Qt.Key_Enter) { event.accepted = true; focus = false; fd.entered(); fd.leave() }
            else if (k === Qt.Key_Escape) { event.accepted = true; focus = false; fd.cancelled(); fd.leave() }
            else if (k === Qt.Key_Up || k === Qt.Key_Down || k === Qt.Key_Tab || k === Qt.Key_Backtab) { event.accepted = true; focus = false; fd.gaveKeys(event); fd.leave(event) }
        }
        Text {
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: !input.text && !input.preeditText
            text: fd.placeholder
            elide: Text.ElideRight
            color: fd.pal.fgSmall
            font: input.font
        }
    }
    Item {
        id: eye
        anchors { right: parent.right; rightMargin: fd.secret ? fd.u(6) : 0; verticalCenter: parent.verticalCenter }
        visible: fd.secret
        width: fd.secret ? fd.u(28) : 0; height: fd.u(28)
        Text {
            anchors.centerIn: parent
            text: fd.shown ? "visibility_off" : "visibility"
            color: em.containsMouse ? fd.pal.fg : fd.pal.fgDim
            font.family: Tokens.font.icons
            font.pixelSize: fd.u(18)
        }
        MouseArea { id: em; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { fd.shown = !fd.shown; input.forceActiveFocus() } }
    }
}
