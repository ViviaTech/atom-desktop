import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import Atom
import Rice
import "../../news.js" as News

// The notifications' list: the running copies first, then the messages by app, newest app first (Notify). A press opens a
// message where it is; three show per app, the rest behind "2 more"; clearing an app (or everything) leaves "Cleared, Undo"
// in its place for a moment. It's as tall as it needs, up to `room`, then it scrolls, soft where it's cut. What's put
// inside goes under the messages (the apps in the background).
Item {
    id: nl
    required property RicePalette pal
    property real ui: 1
    property real room: 1e6                     // how tall it may get
    property string group: ""                   // the app it's opened for (its key): its newest message open
    property alias view: flick
    property bool footed: false                 // there's something for the foot
    default property alias foot: footCol.data
    signal gone()                               // something else was opened from it: the panel can go
    signal keysBack()                           // from an answer
    signal gaveKeys(var event)
    function u(n) { return Math.round(n * ui) }
    // the small words, on a card (a little of the text's colour over the panel)
    readonly property var ground: pal.ground ? C.mix(pal.ground, pal.fg, 0.05) : null
    readonly property color small: pal.inkOn(pal.fgDim, 4.5, ground)

    property var openId: -1                     // the message that's open
    property var answerId: -1                   // ... and being answered
    property var wide: ({})                     // gid -> all its messages show
    property double now: Date.now()
    Timer { running: nl.visible; interval: 20000; repeat: true; onTriggered: nl.now = Date.now() }
    // it opens on the newest message of the app it was asked for, else the newest of all; nothing counts as seen by that
    function start() {
        now = Date.now()
        wide = ({}); answerId = -1
        const g = Notify.apps.find(x => x.key === group) || Notify.apps[0]
        openId = g ? g.items[0].id : -1
        flick.contentY = 0
    }
    function press(g, item) {
        answerId = -1
        openId = openId === item.id ? -1 : item.id
        Notify.markSeen(g.key)
    }
    // where the keys start: the open message
    function first() {
        for (let i = 0; i < cards.count; i++) { const c = cards.itemAt(i); const h = c ? c.openHead() : null; if (h) return h }
        return null
    }

    implicitHeight: Math.min(room, col.implicitHeight)
    // The soft edge's layers switch a turn after what's cut does: toggled inside a geometry change they bring plasmashell down
    readonly property bool cut: flick.contentHeight > flick.height + 1
    property bool fade: false
    onCutChanged: Qt.callLater(() => { if (nl) nl.fade = nl.cut })
    layer.enabled: fade
    layer.effect: MultiEffect { maskEnabled: true; maskSource: shade; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
    Rectangle {
        id: shade
        anchors.fill: parent
        visible: false
        layer.enabled: nl.fade
        gradient: Gradient {
            GradientStop { position: 0; color: flick.contentY > 1 ? "transparent" : "black" }
            GradientStop { position: Math.min(0.2, nl.u(26) / Math.max(1, nl.height)); color: "black" }
            GradientStop { position: Math.max(0.8, 1 - nl.u(34) / Math.max(1, nl.height)); color: "black" }
            GradientStop { position: 1; color: flick.contentY + flick.height < flick.contentHeight - 1 ? "transparent" : "black" }
        }
    }
    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: col.implicitHeight
        clip: true
        interactive: contentHeight > height + 1
        boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: col
            width: flick.width
            spacing: nl.u(10)

            // ---- the copies under way
            Repeater {
                model: Notify.jobs
                delegate: Rectangle {
                    id: job
                    required property int index
                    required property var model
                    readonly property bool over: Notify.over(model.jobState)
                    readonly property int stopCol: 0
                    visible: !(over && Notify.allHeld)
                    Layout.fillWidth: true
                    implicitHeight: jobRow.implicitHeight + nl.u(24)
                    radius: nl.u(18)
                    color: C.alpha(nl.pal.fg, 0.045)
                    border.width: 1
                    border.color: C.alpha(nl.pal.edge, Tokens.alpha.outline)
                    RowLayout {
                        id: jobRow
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: nl.u(12) }
                        spacing: nl.u(12)
                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignTop
                            implicitWidth: nl.u(30); implicitHeight: implicitWidth
                            source: News.icon(job.model.applicationIconName, job.model.iconName, job.model.desktopEntry)
                            fallback: News.NOBODY
                        }
                        JobLines {
                            Layout.fillWidth: true
                            pal: nl.pal; ui: nl.ui
                            dim: nl.small
                            says: Notify.jobText(job.model)
                            percent: job.model.percentage || 0
                            over: job.over
                            failed: job.over && job.model.jobError > 0
                            paused: Notify.paused(job.model.jobState)
                            canPause: job.model.suspendable === true
                            canStop: job.model.killable === true
                            onAsked: what => Notify.jobAct(Notify.jobs, Notify.jobs.index(job.index, 0), what)
                        }
                        IconPush {
                            Layout.alignment: Qt.AlignTop
                            visible: job.over
                            pal: nl.pal; ui: nl.ui; size: 26; quiet: true; icon: "close"; label: "Dismiss"
                            onClicked: Notify.jobAct(Notify.jobs, Notify.jobs.index(job.index, 0), "dismiss")
                        }
                    }
                }
            }

            // ---- the messages, by app
            Repeater {
                id: cards
                model: Notify.order
                delegate: Rectangle {
                    id: card
                    required property string gid
                    // (what it showed last, while it goes)
                    property var g: ({ key: "", name: "", icon: "", unread: 0, cleared: 0, items: [] })
                    readonly property var fresh: Notify.info[gid]
                    onFreshChanged: take()
                    Component.onCompleted: take()
                    function take() { if (fresh) { g = fresh; if (!g.cleared) News.sync(mine, g.items.map(i => i.id), "nid") } }
                    ListModel { id: mine }      // { nid }, in place
                    readonly property bool all: nl.wide[g.key] === true
                    readonly property int stopCol: 0
                    // the newest three, and the open one wherever it is
                    function shows(i, id) { return i < 3 || all || id === nl.openId }
                    readonly property int hidden: { let n = 0; if (!g.cleared) for (let i = 3; i < g.items.length; i++) if (!shows(i, g.items[i].id)) n++; return n }
                    function openHead() { for (let i = 0; i < rows.count; i++) { const r = rows.itemAt(i); if (r && r.opened) return r.head } return null }

                    Layout.fillWidth: true
                    implicitHeight: g.cleared ? nl.u(48) : gcol.implicitHeight + nl.u(16)
                    radius: nl.u(18)
                    color: C.alpha(nl.pal.fg, g.cleared ? 0.025 : 0.045)
                    border.width: 1
                    border.color: C.alpha(nl.pal.edge, Tokens.alpha.outline)

                    RowLayout {     // just cleared: the way back
                        visible: !!card.g.cleared
                        anchors { fill: parent; leftMargin: nl.u(18); rightMargin: nl.u(9) }
                        Text {
                            Layout.fillWidth: true
                            text: "Cleared"
                            color: nl.small
                            font.family: Tokens.font.ui
                            font.pixelSize: nl.u(13)
                        }
                        Push { id: undoPush; pal: nl.pal; ui: nl.ui; icon: "undo"; text: "Undo"; implicitHeight: nl.u(30); onClicked: Notify.undo(card.g.key) }
                    }
                    ColumnLayout {
                        id: gcol
                        visible: !card.g.cleared
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: nl.u(8) }
                        spacing: nl.u(2)
                        RowLayout {     // whose they are
                            Layout.fillWidth: true
                            Layout.leftMargin: nl.u(6)
                            Layout.rightMargin: nl.u(10)
                            Layout.preferredHeight: nl.u(30)
                            spacing: nl.u(10)
                            Kirigami.Icon { implicitWidth: nl.u(22); implicitHeight: implicitWidth; source: card.g.icon || News.NOBODY; fallback: News.NOBODY }
                            Text {
                                Layout.fillWidth: true
                                text: card.g.name || ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: nl.pal.fg
                                font.family: Tokens.font.ui
                                font.weight: Font.DemiBold
                                font.pixelSize: nl.u(14)
                            }
                            Text {
                                visible: card.g.unread > 0
                                text: card.g.unread + " new"
                                color: nl.pal.inkOn(nl.pal.primary, 4.5, nl.ground)
                                font.family: Tokens.font.ui
                                font.weight: Font.DemiBold
                                font.pixelSize: nl.u(12)
                            }
                        }
                        Repeater {
                            id: rows
                            model: mine
                            delegate: NewsItem {
                                required property int index
                                required property var nid
                                Layout.fillWidth: true
                                visible: card.shows(index, nid)
                                pal: nl.pal; ui: nl.ui
                                now: nl.now
                                appName: card.g.name || ""
                                item: (card.g.items || []).find(i => i.id === nid) || null
                                opened: nl.openId === nid
                                answering: opened && nl.answerId === nid
                                onPressed: nl.press(card.g, item)
                                onAnswer: on => { nl.answerId = on ? nid : -1; if (on) Notify.markSeen(card.g.key) }
                                onGone: { Notify.markSeen(card.g.key); nl.gone() }
                                onKeysBack: nl.keysBack()
                                onGaveKeys: event => nl.gaveKeys(event)
                            }
                        }
                        RowLayout {     // the rest of them; all of them away
                            readonly property int count: (card.g.items || []).length
                            visible: count > 1
                            Layout.fillWidth: true
                            Layout.topMargin: nl.u(4)
                            Layout.leftMargin: nl.u(2)
                            Layout.rightMargin: nl.u(2)
                            Push {
                                id: more
                                visible: card.hidden > 0 || (card.all && parent.count > 3)
                                pal: nl.pal; ui: nl.ui; small: true
                                icon: card.all ? "keyboard_arrow_up" : "keyboard_arrow_down"
                                text: card.all ? "Show less" : card.hidden + " more"
                                onClicked: {
                                    const w = Object.assign({}, nl.wide)
                                    w[card.g.key] = !card.all
                                    nl.wide = w
                                    if (w[card.g.key]) Notify.markSeen(card.g.key)
                                }
                            }
                            Item { Layout.fillWidth: true }
                            Push { pal: nl.pal; ui: nl.ui; small: true; text: "Clear"; onClicked: Notify.clearApp(card.g.key) }
                        }
                    }
                }
            }
            ColumnLayout { id: footCol; Layout.fillWidth: true; visible: nl.footed; spacing: nl.u(8) }
        }
    }
}
