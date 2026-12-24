import QtQuick
import QtQuick.Layouts
import Rice

// The line an answer to a message is typed in, on its card or in the notifications' list: Enter (or the button) sends it,
// Esc goes back. Nothing is sent empty.
ColumnLayout {
    id: an
    required property RicePalette pal
    property real ui: 1
    property string placeholder: ""
    property color small: pal.fgSmall
    property alias text: line.text
    property alias typing: line.typing
    property alias line: line
    signal sent(string text)
    signal cancelled()
    signal edited()
    signal gaveKeys(var event)
    function u(n) { return Math.round(n * ui) }
    function start() { line.activate() }
    function send() {
        const t = line.text.trim()
        if (t) an.sent(t)
        else line.activate()
    }

    spacing: u(4)
    RowLayout {
        Layout.fillWidth: true
        spacing: an.u(8)
        Field {
            id: line
            pal: an.pal; ui: an.ui
            placeholder: an.placeholder || "Write an answer"
            keeps: true
            implicitHeight: an.u(34)
            onEntered: an.send()
            onCancelled: an.cancelled()
            onEdited: an.edited()
            onGaveKeys: event => an.gaveKeys(event)
        }
        IconPush { pal: an.pal; ui: an.ui; size: 34; strong: true; enabled: line.text.trim() !== ""; icon: "arrow_upward"; label: "Send"; tips: false; onClicked: an.send() }
    }
    Text {
        Layout.leftMargin: an.u(16)
        text: "Enter sends  ·  Esc goes back"
        color: an.small
        font.family: Tokens.font.ui
        font.pixelSize: an.u(11)
    }
}
