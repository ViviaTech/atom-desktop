import QtQuick
import QtQuick.Layouts
import Atom
import Rice
import "../../news.js" as News

// A message in the notifications' list: one line (who, the start of what, when) and, once pressed, the whole of it in the
// same place with its buttons: an answer, what else it offers, its app. Its own cross (Delete, the pad's X) puts it away.
Item {
    id: it
    required property RicePalette pal
    property real ui: 1
    property var item: null                     // Notify.info[...].items' own
    property string appName: ""
    property bool opened: false
    property bool answering: false
    property double now: 0
    signal pressed()                            // open it, or close it again
    signal answer(bool on)
    signal gone()                               // it was answered, or one of its buttons was pressed: the panel goes on without it
    signal keysBack()                           // the keys come back from the answer
    signal gaveKeys(var event)
    function u(n) { return Math.round(n * ui) }

    readonly property var at: item || ({ id: 0, summary: "", body: "", created: 0, actions: [] })
    readonly property string when: News.when(at.created, now)
    readonly property bool over: hover.hovered
    // the small words, on the card and the opened message's box (each a little of the text's colour)
    readonly property var ground: pal.ground ? C.mix(pal.ground, pal.fg, opened ? 0.11 : 0.05) : null
    readonly property color small: pal.inkOn(pal.fgDim, 4.5, ground)
    readonly property alias head: head

    implicitHeight: opened ? body.y + body.implicitHeight + u(10) : u(34)
    Behavior on implicitHeight { enabled: Tokens.speed > 0; NumberAnimation { duration: Tokens.ms(220); easing.type: Tokens.move } }
    clip: true

    HoverHandler { id: hover }
    Rectangle {
        id: box
        anchors.fill: parent
        radius: it.u(12)
        color: C.alpha(it.pal.fg, it.opened ? 0.06 : it.over ? 0.05 : 0)
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
    }
    Item {
        id: head
        width: parent.width
        height: it.opened ? it.u(36) : it.u(34)
        readonly property bool focusStop: true
        readonly property string stopKind: "message"
        readonly property string stopLabel: "message " + it.at.id
        readonly property Item ringItem: box
        readonly property int ringGap: 1
        // open already: its first thing to do
        function activate() { if (!it.opened) it.pressed(); else if (it.at.canReply) it.answer(true); else if (Notify.canOpen(it.at)) it.open(); else it.pressed() }
        function remove() { Notify.dismiss(it.at.id) }
        Accessible.role: Accessible.ListItem
        Accessible.name: it.at.summary + ", " + News.plain(it.at.body) + ", " + it.when
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: it.pressed() }
        Text {
            id: who
            anchors { left: parent.left; leftMargin: it.u(10); verticalCenter: parent.verticalCenter }
            width: Math.min(implicitWidth, it.opened || !line.text ? parent.width - whenText.width - it.u(34) : parent.width * 0.42)
            text: it.at.summary || News.plain(it.at.body)
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: it.pal.fg
            font.family: Tokens.font.ui
            font.weight: Font.DemiBold
            font.pixelSize: it.u(13)
        }
        Text {
            id: line
            anchors { left: who.right; leftMargin: it.u(8); right: whenText.left; rightMargin: it.u(8); verticalCenter: parent.verticalCenter }
            visible: opacity > 0
            opacity: it.opened ? 0 : 1
            text: it.at.summary ? News.plain(it.at.body) : ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: it.small
            font.family: Tokens.font.ui
            font.pixelSize: it.u(13)
        }
        Text {
            id: whenText
            anchors { right: parent.right; rightMargin: it.u(10); verticalCenter: parent.verticalCenter }
            opacity: it.over ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
            text: it.when
            color: it.small
            font.family: Tokens.font.ui
            font.pixelSize: it.u(11)
        }
        IconPush {      // (where the time was, while the pointer is on the message)
            anchors { right: parent.right; rightMargin: it.u(4); verticalCenter: parent.verticalCenter }
            pal: it.pal; ui: it.ui
            size: 26
            quiet: true
            icon: "close"
            label: "Dismiss"
            tips: false
            readonly property bool focusStop: false
            visible: opacity > 0
            opacity: it.over ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
            onClicked: head.remove()
        }
    }
    function open() { Notify.openApp(it.at); it.gone() }

    ColumnLayout {
        id: body
        anchors { left: parent.left; right: parent.right; leftMargin: it.u(10); rightMargin: it.u(10) }
        y: head.height - it.u(4)
        visible: it.opened
        spacing: it.u(10)
        Text {
            Layout.fillWidth: true
            visible: text !== "" && it.at.summary !== ""
            text: it.at.body
            textFormat: Text.StyledText
            wrapMode: Text.Wrap
            linkColor: it.pal.inkOn(it.pal.primary, 4.5, it.ground)
            color: it.small
            font.family: Tokens.font.ui
            font.pixelSize: it.u(13)
            lineHeight: 1.1
            onLinkActivated: link => { if (Shell.debug) console.warn("ATOM news link", link); else { Shell.close(); Qt.openUrlExternally(link) } }
        }
        Flow {
            Layout.fillWidth: true
            visible: !it.answering && (it.at.canReply === true || it.at.actions.length > 0 || Notify.canOpen(it.at))
            spacing: it.u(8)
            Push { pal: it.pal; ui: it.ui; visible: it.at.canReply === true; strong: true; icon: "reply"; text: it.at.replyLabel || "Reply"; implicitHeight: it.u(30); onClicked: it.answer(true) }
            Repeater {
                model: it.opened ? it.at.actions : []
                delegate: Push {
                    required property var modelData
                    pal: it.pal; ui: it.ui
                    implicitHeight: it.u(30)
                    text: modelData.label
                    onClicked: { Notify.markSeen(Notify.keyOf(it.at.entry, it.at.app)); Notify.invoke(it.at.id, modelData.name) }
                }
            }
            Push { pal: it.pal; ui: it.ui; visible: Notify.canOpen(it.at); text: "Open " + it.appName; implicitHeight: it.u(30); onClicked: it.open() }
        }
        Loader {
            id: field
            Layout.fillWidth: true
            active: it.answering
            visible: active
            sourceComponent: Answer {
                pal: it.pal; ui: it.ui
                small: it.small
                placeholder: it.at.replyHint || "Answer " + it.at.summary
                Component.onCompleted: { text = Notify.drafts[it.at.id] || ""; start() }
                onEdited: { const d = Object.assign({}, Notify.drafts); d[it.at.id] = text; Notify.drafts = d }
                onSent: t => { const id = it.at.id, key = Notify.keyOf(it.at.entry, it.at.app); it.answer(false); it.keysBack(); Notify.markSeen(key); Notify.reply(id, t) }
                onCancelled: { it.answer(false); it.keysBack() }
                onGaveKeys: event => it.gaveKeys(event)
            }
        }
    }
}
