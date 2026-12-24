import QtQuick
import QtQuick.Layouts
import Atom
import Rice
import "parts"

// The notifications' panel: what's running, the messages by app (parts/NewsList.qml), and under them what its widget puts in
// (com.viviatech.status: the apps in the background), named by what there is. Everything in it answers to the keys and the
// pad (parts/Walker.qml); Delete (X) puts a message away.
FocusScope {
    id: np
    required property RicePalette pal
    property real ui: 1
    property real maxHeight: 0
    property bool active: false
    property string group: ""                   // the app it was opened for
    property string footTitle: "In the background"
    property bool footed: false                 // the widget has something for the foot
    default property alias foot: footSlot.data
    function u(n) { return Math.round(n * ui) }

    implicitWidth: u(420)
    implicitHeight: main.implicitHeight
    Keys.onPressed: event => { event.accepted = walk.press(event.key) }

    readonly property bool news: Notify.any
    Component.onCompleted: { list.start(); if (Shell.debug) report.start() }

    PopupIn {
        anchors.fill: parent
        active: np.active
        ricePalette: np.pal
        SelectorLayer {
            selector: walk.selector
            anchors.fill: parent
            visible: walk.keyed && !!walk.focusItem
            part: "glow"
            // (none under a message: it has a box of its own, and its small words are to stay readable)
            glow: C.alpha(np.pal.primary, walk.focusItem && walk.focusItem.stopKind === "message" ? 0 : 0.14); blur: np.u(22); spread: np.u(1)
        }
        ColumnLayout {
            id: main
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: np.u(12)
            RowLayout {
                id: head
                Layout.fillWidth: true
                Layout.leftMargin: np.u(4)
                Text {
                    Layout.fillWidth: true
                    text: np.news || !np.footed ? "Notifications" : np.footTitle
                    elide: Text.ElideRight
                    color: np.pal.fg
                    font.family: Tokens.font.display
                    font.weight: Font.ExtraBold
                    font.pixelSize: np.u(20)
                }
                Push { id: clear; visible: Notify.apps.length > 0; pal: np.pal; ui: np.ui; text: "Clear all"; implicitHeight: np.u(30); onClicked: Notify.clearAll() }
                Item { visible: !clear.visible; implicitHeight: np.u(30) }      // (the title stays where it is)
            }
            NewsList {
                id: list
                Layout.fillWidth: true
                pal: np.pal; ui: np.ui
                room: np.maxHeight > 0 ? np.maxHeight - head.implicitHeight - main.spacing : 1e6
                group: np.group
                footed: np.footed || !np.news
                onGone: Shell.close()
                onKeysBack: { np.forceActiveFocus(); walk.keyed = true; Qt.callLater(walk.refocus) }
                onGaveKeys: event => { np.forceActiveFocus(); walk.keyed = true; walk.press(event.key) }

                Text {
                    Layout.leftMargin: np.u(4)
                    visible: !np.news
                    text: "No notifications"
                    color: np.pal.fgSmall
                    font.family: Tokens.font.ui
                    font.pixelSize: np.u(13)
                }
                Text {
                    Layout.leftMargin: np.u(4)
                    Layout.topMargin: np.u(4)
                    visible: np.news && np.footed
                    text: np.footTitle
                    color: np.pal.fgSmall
                    font.family: Tokens.font.ui
                    font.weight: Font.DemiBold
                    font.pixelSize: np.u(11)
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: 0.6
                }
                Item {
                    id: footSlot
                    Layout.fillWidth: true
                    visible: np.footed
                    implicitHeight: children.length ? children[0].implicitHeight : 0
                }
            }
        }
        Walker {
            id: walk
            anchors.fill: parent
            page: main
            view: list.view
            pal: np.pal; ui: np.ui
            log: "news"
            first: () => list.first() || walk.stops().find(s => s.stopKind === "message")
        }
    }
    Timer {     // tests (Shell.debug): where everything that can be pressed is, once the sheet has grown
        id: report
        interval: 900
        repeat: true
        property string last: ""
        onTriggered: {
            const at = walk.stops().map(s => { const r = s.ringItem && s.stopKind !== "message" ? s.ringItem : s, p = r.mapToGlobal(r.width / 2, r.height / 2); return (s.stopLabel || s.stopKind) + " " + Math.round(p.x) + " " + Math.round(p.y) })
            const now = at.join("; ")
            if (now === last) return
            last = now
            for (const a of at) console.warn("ATOM news at", a)
        }
    }
}
