import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.kquickcontrolsaddons as KQCA
import org.kde.notificationmanager as NM
import Rice
import "news.js" as News
import "panels/parts"

// A screen's notification cards (in its SheetWindow): they show on the screen you're working on (the
// active window's; the main bar's when none), grow out of the status island (or the bar's corner),
// settle in a stack above it, newest nearest the island, and fold back into it when they go (or come in at the
// corner of the screen that was chosen: `corner`). The same
// app and sender (a chat) share one card with a count. Three at most; the rest wait behind "n more".
// While a panel is open over that spot (`avoid`) they stand beside it, or above it, and slide back when it closes.
// Hover holds a card; a click runs its default action; the actions are pills, an answer is typed in the card itself
// (it stays up meanwhile; the window gives it the keyboard: `answering`), a job shows what it's doing, with Pause and
// Stop. A card that goes leaves its message in the list, with its buttons (Notify.putAway); a running job's card can be
// put away too: the job stays at the top of the list, and says when it's done.
// Do Not Disturb holds everything but critical ones (they still go to the history and the beads).
Item {
    id: toasts
    required property string screenName
    required property RicePalette pal
    property real ui: 1
    property rect island: Qt.rect(width - u(64), height - u(52), u(48), u(36))   // this window's coordinates (default: the bar's corner)
    property var sideBar: null                  // the bar that island is on, when it stands on a side of the screen ({edge, x, width}), else null
    property string corner: "bar"               // where they come in: over that island, or in a corner of the screen: "tr", "tl", "br"
    property var room: ({ top: 0, bottom: 0 })  // what the taskbar takes there, at the top and at the bottom
    property bool blocked: false                // the notifications' panel is open here: news goes there
    property var avoid: null                    // the panel that's open here (this window's coordinates), or null
    property string material: ""                // the cards' material (Glass): the screen's windows material
    property size screenSize: Qt.size(width, height)    // (this window covers its screen)
    function u(n) { return Math.round(n * ui) }

    // What the cards' text lies on. KWin doesn't blur behind a card (it grows and moves), so in a material that shows what's
    // behind it (Blur, Sanded glass, Clear) a card has a ground of its own: whatever page lies under it, it reads. Liquid
    // glass keeps itself readable.
    readonly property bool grounded: material !== "liquid" && Prefs.materialSeeThrough(material)
    readonly property real groundAlpha: 0.94
    readonly property color ground: grounded ? C.mix(C.rgb(pal.light ? "#000000" : "#ffffff"), pal.surfaceLowest, groundAlpha)
                                             : Prefs.ground("windows", material, pal) || pal.surface

    readonly property color dim: pal.inkOn(pal.fgDim, 4.5, ground)

    // the screen they show on: where the bar's islands are (they grow out of its status island; kwin/rice_islands
    // keeps the islands off a fullscreen game, so the cards stay off it too), else the active window's
    readonly property string home: Shell.home(mainScreen)
    readonly property string mainScreen: {
        for (const k in Shell.islands) if (k.endsWith("/control")) return k.split("/")[0]
        return ""
    }
    readonly property bool here: home === screenName || (home === "" && screenName !== "")
    readonly property bool busy: here && popups.count > 0       // cards to show: the window must be up
    onBusyChanged: if (busy) Reader.watch(stack); else Reader.unwatch(stack)

    NM.Settings { id: settings }
    NM.Notifications {
        id: popups
        showNotifications: true
        showJobs: true
        showExpired: false
        showDismissed: false
        sortMode: NM.Notifications.SortByDate
        sortOrder: Qt.AscendingOrder
        groupMode: NM.Notifications.GroupDisabled
        urgencies: NM.Notifications.NormalUrgency | NM.Notifications.CriticalUrgency
        blacklistedDesktopEntries: settings.popupBlacklistedApplications
        blacklistedNotifyRcNames: settings.popupBlacklistedServices
    }
    readonly property bool quiet: Notify.quiet
    // bumped as rows come and go or say who they're from: a new row's text arrives after the row itself, and the chat
    // grouping below (chatAt) reads rows by hand (data() isn't tracked by bindings). Not for the rest: how far a copy is comes many times
    // a second, and its card has that from its own row
    property int rev: 0
    readonly property var groupedBy: [NM.Notifications.IdRole, NM.Notifications.TypeRole, NM.Notifications.DesktopEntryRole,
                                      NM.Notifications.ApplicationNameRole, NM.Notifications.SummaryRole, NM.Notifications.JobStateRole]
    Connections {
        target: popups
        function onDataChanged(topLeft, bottomRight, roles) { if (!roles || !roles.length || roles.some(r => toasts.groupedBy.indexOf(r) >= 0)) toasts.rev++ }
        function onRowsInserted() { toasts.rev++ }
        function onRowsRemoved() { toasts.rev++ }
        function onModelReset() { toasts.rev++ }
    }
    // a card goes with the earlier messages it stood for (from the newest down: rows shift as they go;
    // here, not in the card: removing its row destroys the card mid-loop)
    function dismiss(row, chat, closeIt) {
        for (let i = row; i >= 0; i--) {
            if (i !== row && chatAt(i) !== chat) continue
            const ix = popups.index(i, 0)
            // (a job under way can't be closed, only its card: Notify.jobs keeps it)
            if (popups.data(ix, NM.Notifications.TypeRole) === NM.Notifications.JobType && !Notify.over(popups.data(ix, NM.Notifications.JobStateRole)))
                popups.setData(ix, true, NM.Notifications.DismissedRole)
            else if (closeIt) popups.close(ix)
            else Notify.putAway(popups, ix)
        }
    }
    // the message being answered (its id): its card stays, whatever comes; the window watches it for the keyboard
    property var answeringId: -1
    readonly property bool answering: answeringId !== -1
    property Item answerCard: null
    function answer(card, on) { answeringId = on ? card.model.notificationId : -1; answerCard = on ? card : null }
    // the keyboard went elsewhere: an answer with nothing in it is given up, one half written waits
    function keysLeft() { if (answerCard && !answerCard.typed) answer(null, false) }
    function chatAt(i) {
        const ix = popups.index(i, 0), id = popups.data(ix, NM.Notifications.IdRole)
        if (popups.data(ix, NM.Notifications.TypeRole) === NM.Notifications.JobType) return "job|" + id
        if (id === answeringId) return "answer|" + id       // (what comes from the same person meanwhile gets a card of its own)
        return String(popups.data(ix, NM.Notifications.DesktopEntryRole) || popups.data(ix, NM.Notifications.ApplicationNameRole) || "")
             + "|" + String(popups.data(ix, NM.Notifications.SummaryRole) || "")
    }

    // the shapes that take the pointer (for the window's input mask), window coordinates
    property var shapes: []
    function measure() {
        const out = []
        for (let i = 0; i < stack.children.length; i++) {
            const c = stack.children[i]
            if (!c.visible || c.height < 2 || !c.isCard || c.leaving) continue    // a folding card lets go at once
            const p = c.mapToItem(toasts, 0, 0)
            out.push({ x: p.x, y: p.y, width: c.width, height: c.height, radius: u(20) })
        }
        if (more.visible) { const p = more.mapToItem(toasts, 0, 0); out.push({ x: p.x, y: p.y, width: more.width, height: more.height, radius: more.height / 2 }) }
        shapes = out
        tell()
    }
    function report() {     // tests: each card (its title), and what can be pressed on it
        const at = (what, it) => { const p = it.mapToGlobal(it.width / 2, it.height / 2); console.warn("ATOM card at", what, Math.round(p.x), Math.round(p.y)) }
        const walk = it => { for (const c of it.children) { if (!c.visible) continue; if (c.focusStop) at(c.stopLabel, c); else walk(c) } }
        for (const c of stack.children) if (c.isCard && c.visible && !c.leaving) { at("card " + (c.isJob ? "job" : c.model.summary), c); walk(c) }
    }
    // where they are, for the shell (Shell.underCards)
    function tell() {
        const s = Window.window ? Window.window.screen : null
        if (!s || !shapes.length) { Shell.setCards(screenName, null); return }
        const x = Math.min(...shapes.map(r => r.x)), y = Math.min(...shapes.map(r => r.y))
        Shell.setCards(screenName, { x: s.virtualX + x, y: s.virtualY + y, width: Math.max(...shapes.map(r => r.x + r.width)) - x, height: Math.max(...shapes.map(r => r.y + r.height)) - y })
    }
    Component.onDestruction: Shell.setCards(screenName, null)
    Timer { id: remeasure; interval: 30; onTriggered: toasts.measure() }
    // again once the stack's move has played: measured mid-way, a card that slid down when another left kept
    // a shape over the bar (it took the status island's clicks until the next toast)
    Timer { id: settled; interval: Tokens.ms(420) + 40; onTriggered: { toasts.measure(); if (Shell.debug) toasts.report() } }
    function remeasureSoon() { remeasure.restart(); settled.restart() }

    // ------------------------------------------------------------------ the stack
    readonly property real cardW: u(380)
    // what they grow out of: the island, or a spot at the edge of the screen in their corner
    readonly property bool byBar: corner === "bar"
    readonly property var beside: byBar ? sideBar : null
    readonly property rect out: byBar ? island : Qt.rect(corner === "tl" ? u(24) : width - u(72), corner === "br" ? height - room.bottom - u(8) : room.top + u(8), u(48), 0)
    readonly property real edgeRight: corner === "tl" ? u(24) + cardW : Math.min(width - u(byBar ? 12 : 24), out.x + out.width)    // (not "right": FINAL on every Item)
    readonly property real homeX: !beside ? Math.max(u(12), edgeRight - cardW)
                                  : beside.edge === "left" ? beside.x + beside.width + u(12) : beside.x - u(12) - cardW
    readonly property bool hangs: !beside && out.y + out.height / 2 < height / 2     // from a taskbar at the top: it grows down
    // Where its foot stands (its top, when it hangs): over the island, or beside it on a bar at the screen's side; with a panel open there, on the side of it that has room for a card, else on
    // top of it
    readonly property point place: {
        const a = avoid, gap = u(12), foot = hangs ? out.y + out.height + gap : Math.max(u(170), Math.min(height - gap, beside ? out.y + out.height : out.y - gap))
        if (!a || a.x >= homeX + cardW + gap || a.x + a.width + gap <= homeX) return Qt.point(homeX, foot)
        if (a.x + a.width + gap + cardW <= width - u(12)) return Qt.point(a.x + a.width + gap, foot)
        if (a.x - gap - cardW >= u(12)) return Qt.point(a.x - gap - cardW, foot)
        return Qt.point(homeX, hangs ? Math.min(height - u(170), a.y + a.height + gap) : Math.max(u(170), a.y - gap))
    }
    property real footX: place.x
    property real footY: place.y
    readonly property bool cardsUp: cards.shownCount > 0
    Behavior on footX { enabled: toasts.cardsUp; NumberAnimation { duration: Tokens.ms(420); easing.type: Tokens.move } }
    Behavior on footY { enabled: toasts.cardsUp; NumberAnimation { duration: Tokens.ms(420); easing.type: Tokens.move } }
    onFootXChanged: remeasureSoon()
    onFootYChanged: remeasureSoon()
    property double now: Date.now()
    Timer { running: toasts.busy; interval: 20000; repeat: true; triggeredOnStart: true; onTriggered: toasts.now = Date.now() }

    Column {
        id: stack
        x: Math.round(toasts.footX)
        y: Math.round(toasts.footY) - (toasts.hangs ? 0 : height)
        width: toasts.cardW
        spacing: toasts.u(10)
        onPositioningComplete: toasts.remeasureSoon()
        move: Transition { NumberAnimation { properties: "y"; duration: Tokens.ms(420); easing.type: Tokens.grow } }

        Rectangle {     // more waiting
            id: more
            readonly property bool isCard: false
            readonly property int hidden: Math.max(0, cards.shownCount - 3)
            visible: hidden > 0 && toasts.here
            anchors.right: parent.right
            height: toasts.u(28)
            width: moreText.implicitWidth + toasts.u(24)
            radius: height / 2
            color: C.alpha(toasts.pal.surfaceLowest, toasts.groundAlpha)
            border.width: 1
            border.color: C.alpha(toasts.pal.edge, Tokens.alpha.outline)
            Text { id: moreText; anchors.centerIn: parent; text: more.hidden + " more"; color: toasts.dim; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: toasts.u(12) }
        }

        Repeater {
            id: cards
            model: popups
            // a card per chat: the newest of its app + sender only
            property int shownCount: 0
            function recount() { let n = 0; for (let i = 0; i < count; i++) { const c = itemAt(i); if (c && c.lead) n++ } shownCount = n }
            onCountChanged: Qt.callLater(recount)
            delegate: Item {
                id: card
                required property int index
                required property var model
                readonly property bool isCard: true
                readonly property string chat: { toasts.rev; toasts.answeringId; return toasts.chatAt(index) }
                // later cards of the same chat absorb this one
                readonly property int later: {
                    toasts.rev
                    let n = 0
                    for (let i = index + 1; i < popups.count; i++) if (toasts.chatAt(i) === chat) n++
                    return n
                }
                readonly property int earlier: {
                    toasts.rev
                    let n = 0
                    for (let i = 0; i < index; i++) if (toasts.chatAt(i) === chat) n++
                    return n
                }
                readonly property bool lead: later === 0
                readonly property bool isJob: model.type === NM.Notifications.JobType
                readonly property bool jobOver: isJob && Notify.over(model.jobState)
                readonly property bool jobFailed: jobOver && model.jobError > 0
                readonly property bool critical: model.urgency === NM.Notifications.CriticalUrgency
                readonly property bool canReply: model.hasReplyAction === true
                readonly property bool answered: !isJob && toasts.answeringId === model.notificationId      // (an answer is being typed)
                readonly property string typed: answerField.item ? answerField.item.text.trim() : ""
                readonly property int slot: {          // 0 = nearest the island
                    toasts.rev
                    let n = 0
                    for (let i = index + 1; i < cards.count; i++) { const c = cards.itemAt(i); if (c && c.lead) n++ }
                    return n
                }
                readonly property bool shown: toasts.here && (answered || (lead && slot < 3)) && !toasts.blocked && (!toasts.quiet || critical)
                visible: shown || leaving
                width: stack.width
                height: visible ? body.implicitHeight : 0
                onLeadChanged: Qt.callLater(cards.recount)
                Component.onCompleted: { Qt.callLater(cards.recount); tell(); if (shown) { grow.restart(); popups.playSoundHint(popups.index(index, 0)) } }
                Component.onDestruction: {
                    toasts.remeasureSoon()     // a gone card may not move the others (no new positioning)
                    if (toasts.answerCard === card) toasts.answer(null, false)
                }
                onShownChanged: { if (shown && !leaving) grow.restart(); tell() }
                // for a screen reader: each message as it comes
                property bool told: false
                function tell() {
                    if (!shown || told || isJob) return
                    told = true
                    Reader.say(card, [model.applicationName, model.summary, News.plain(model.body || "")].filter(w => w).join(". "))
                }
                Accessible.role: Accessible.Grouping
                Accessible.name: [model.applicationName, model.summary].filter(w => w).join(": ")

                // Its buttons stay good for as long as the message is around (Notify.putAway): left to itself, Plasma takes
                // them away after a minute or so
                readonly property bool buttons: canReply || model.hasDefaultAction === true || (model.actionNames || []).length > 0
                onButtonsChanged: if (buttons) Qt.callLater(() => { if (card) popups.stopTimeout(popups.index(card.index, 0)) })

                // time: its own, or what was chosen (critical ones stay, and a job that isn't done); hover holds it
                property bool leaving: false
                readonly property real born: Date.now()
                readonly property bool stays: critical || answered || (isJob && (!jobOver || jobFailed))
                Timer {
                    id: life
                    interval: card.model.timeout > 0 ? card.model.timeout : Notify.showMs
                    running: card.shown && !card.stays && !hold.hovered && !card.leaving
                    onTriggered: card.leave(false)
                }
                Timer {     // it never shows (Do Not Disturb, the list open): it's in the list
                    interval: 100
                    running: toasts.here && !card.shown && !card.leaving && (toasts.quiet || toasts.blocked) && !card.critical && !card.isJob
                    onTriggered: Notify.putAway(popups, popups.index(card.index, 0))
                }
                function leave(closeIt) {
                    if (toasts.answerCard === card) toasts.answer(null, false)
                    if (Shell.debug) console.warn("ATOM card leaves", card.model.summary, "after", Math.round((Date.now() - born) / 100))
                    leaving = true
                    toasts.remeasureSoon()
                    fold.closeIt = closeIt
                    fold.restart()
                }

                // grows out of the island: from its rect to the card's (beside a panel, out of the bar under it)
                property real g: 1
                readonly property point from: {
                    const aside = toasts.place.x !== toasts.homeX
                    return toasts.mapToItem(card, aside ? toasts.place.x + toasts.cardW / 2 : toasts.out.x + toasts.out.width / 2, toasts.out.y + toasts.out.height / 2)
                }
                NumberAnimation { id: grow; target: card; property: "g"; from: 0; to: 1; duration: Tokens.ms(480); easing.type: Tokens.grow }
                SequentialAnimation {
                    id: fold
                    property bool closeIt: false
                    NumberAnimation { target: card; property: "g"; to: 0; duration: Tokens.ms(300); easing.type: Easing.InOutCubic }
                    ScriptAction { script: toasts.dismiss(card.index, card.chat, fold.closeIt) }
                }

                Item {
                    id: body
                    width: parent.width
                    implicitHeight: col.implicitHeight + toasts.u(28)
                    height: implicitHeight
                    opacity: Math.min(1, card.g * 1.6)
                    transform: [
                        Scale {
                            origin.x: card.from.x; origin.y: card.from.y
                            xScale: 0.25 + 0.75 * card.g; yScale: 0.25 + 0.75 * card.g
                        }
                    ]
                    HoverHandler { id: hold }
                    Rectangle { visible: toasts.grounded; anchors.fill: parent; radius: toasts.u(20); color: C.alpha(toasts.pal.surfaceLowest, toasts.groundAlpha) }
                    Glass {         // the windows' material, lit at the top in the app's colour
                        anchors.fill: parent
                        radius: toasts.u(20)
                        material: toasts.material
                        area: "windows"
                        pal: toasts.pal
                        screenSize: toasts.screenSize
                        screenPos: Qt.point(stack.x + card.x, stack.y + card.y)
                        fill: Tokens.neutral.dark
                        fillAlpha: 0.9
                        rimA: tint.c
                        rimB: tint.c
                        rimAlpha: hold.hovered || card.answered ? 0.7 : 0.4
                        Behavior on rimAlpha { NumberAnimation { duration: Tokens.fast } }
                        sheen: 0
                        lift: 0
                    }
                    Item {
                        anchors.fill: parent
                        Rectangle {
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
                            height: toasts.u(46)
                            radius: toasts.u(20) - 1
                            gradient: Gradient {
                                GradientStop { position: 0; color: C.alpha(tint.c, 0.16) }
                                GradientStop { position: 1; color: "transparent" }
                            }
                        }
                    }
                    QtObject {
                        id: tint
                        readonly property color c: C.appTint(colors, toasts.pal.primary)
                        // the small words, on the light at the card's top
                        readonly property color ground: C.mix(toasts.ground, c, 0.16)
                        readonly property color name: toasts.pal.inkOn(C.mix(toasts.pal.muted, c, 0.45), 4.5, ground)
                        readonly property color small: toasts.pal.inkOn(toasts.pal.muted, 4.5, ground)
                    }
                    Kirigami.ImageColors { id: colors; source: card.model.applicationIconName || card.model.desktopEntry || "" }
                    MouseArea {
                        anchors.fill: parent
                        enabled: !card.answered && (!card.isJob || card.jobOver)
                        cursorShape: card.model.hasDefaultAction ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (card.model.hasDefaultAction) popups.invokeDefaultAction(popups.index(card.index, 0))
                            card.read()
                            card.leave(false)
                        }
                    }
                    RowLayout {
                        id: col
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: toasts.u(14) }
                        spacing: toasts.u(12)
                        Item {      // the sender's picture (a person's, round), or the app's own icon with nothing around it
                            Layout.alignment: Qt.AlignTop
                            implicitWidth: toasts.u(42); implicitHeight: implicitWidth
                            KQCA.QImageItem {      // drawn through the round mask below
                                id: pic
                                anchors.fill: parent
                                visible: false
                                image: card.model.image
                                fillMode: KQCA.QImageItem.PreserveAspectCrop
                            }
                            Rectangle { id: picMask; anchors.fill: parent; radius: width / 2; visible: false; layer.enabled: true }
                            MultiEffect {
                                anchors.fill: parent
                                visible: !pic.null
                                source: pic
                                maskEnabled: true
                                maskSource: picMask
                            }
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                visible: pic.null
                                width: toasts.u(36); height: width
                                source: News.icon(card.model.iconName, card.model.applicationIconName, card.model.desktopEntry)
                                fallback: News.NOBODY
                            }
                            Kirigami.Icon {     // the app, small on the corner of a picture
                                visible: !pic.null
                                anchors { right: parent.right; bottom: parent.bottom; margins: -toasts.u(4) }
                                width: toasts.u(20); height: width
                                source: card.model.applicationIconName || card.model.desktopEntry || ""
                                fallback: News.NOBODY
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: toasts.u(2)
                            RowLayout {
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    text: (card.model.applicationName || "") + (card.earlier > 0 ? "   ·   +" + card.earlier : "")
                                    elide: Text.ElideRight
                                    color: tint.name
                                    font.family: Tokens.font.ui
                                    font.weight: Font.DemiBold
                                    font.pixelSize: toasts.u(11)
                                }
                                Text {
                                    visible: !card.isJob
                                    text: News.when(card.model.created, toasts.now)
                                    color: tint.small
                                    font.family: Tokens.font.ui
                                    font.pixelSize: toasts.u(11)
                                }
                                Rectangle {     // close (a running job's card only goes to the list)
                                    implicitWidth: toasts.u(20); implicitHeight: implicitWidth; radius: implicitWidth / 2
                                    Accessible.role: Accessible.Button
                                    Accessible.name: "Dismiss"
                                    Accessible.onPressAction: card.leave(true)
                                    opacity: hold.hovered ? 1 : 0
                                    Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
                                    color: C.alpha(toasts.pal.fg, xm.containsMouse ? 0.16 : 0.08)
                                    Text { anchors.centerIn: parent; text: "close"; color: toasts.pal.fg; font.family: Tokens.font.icons; font.pixelSize: toasts.u(13) }
                                    MouseArea { id: xm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: card.leave(true) }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: !card.isJob
                                text: card.model.summary || ""
                                elide: Text.ElideRight
                                color: toasts.pal.fg
                                font.family: Tokens.font.ui
                                font.weight: Font.DemiBold
                                font.pixelSize: toasts.u(14)
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: text !== "" && !card.isJob
                                text: card.model.body || ""
                                textFormat: Text.StyledText
                                wrapMode: Text.Wrap
                                maximumLineCount: 3
                                elide: Text.ElideRight
                                linkColor: toasts.pal.inkOn(toasts.pal.primary, 4.5, toasts.ground)
                                color: toasts.dim
                                font.family: Tokens.font.ui
                                font.pixelSize: toasts.u(13)
                            }
                            Loader {
                                Layout.fillWidth: true
                                active: card.isJob
                                visible: active
                                sourceComponent: JobLines {
                                    pal: toasts.pal; ui: toasts.ui
                                    dim: toasts.dim
                                    says: Notify.jobText(card.model)
                                    percent: card.model.percentage || 0
                                    over: card.jobOver
                                    failed: card.jobFailed
                                    paused: Notify.paused(card.model.jobState)
                                    canPause: card.model.suspendable === true
                                    canStop: card.model.killable === true
                                    onAsked: what => Notify.jobAct(popups, popups.index(card.index, 0), what)
                                }
                            }
                            Flow {      // an answer, and its actions
                                id: pills
                                Layout.fillWidth: true
                                Layout.topMargin: visible ? toasts.u(6) : 0
                                visible: !card.answered && (card.canReply || (card.model.actionLabels || []).length > 0)
                                spacing: toasts.u(6)
                                Push {
                                    visible: card.canReply
                                    pal: toasts.pal; ui: toasts.ui; strong: true; icon: "reply"; implicitHeight: toasts.u(28)
                                    text: card.model.replyActionLabel || "Reply"
                                    onClicked: toasts.answer(card, true)
                                }
                                Repeater {
                                    model: card.model.actionLabels || []
                                    delegate: Push {
                                        required property int index
                                        required property string modelData
                                        pal: toasts.pal; ui: toasts.ui; implicitHeight: toasts.u(28)
                                        text: modelData
                                        onClicked: { popups.invokeAction(popups.index(card.index, 0), card.model.actionNames[index]); card.read(); card.leave(false) }
                                    }
                                }
                            }
                            Loader {        // the answer
                                id: answerField
                                Layout.fillWidth: true
                                Layout.topMargin: toasts.u(6)
                                active: card.answered
                                visible: active
                                sourceComponent: Answer {
                                    pal: toasts.pal; ui: toasts.ui
                                    small: toasts.dim
                                    placeholder: card.model.replyPlaceholderText || "Answer " + (card.model.summary || "")
                                    Component.onCompleted: start()
                                    onSent: text => { popups.reply(popups.index(card.index, 0), text, NM.Notifications.None); card.read(); card.leave(true) }
                                    onCancelled: toasts.answer(card, false)
                                }
                            }
                        }
                    }
                }
                function read() { Notify.markSeen(Notify.keyOf(card.model.desktopEntry, card.model.applicationName)) }
            }
        }
    }
    onHereChanged: remeasure.restart()
    onBlockedChanged: remeasure.restart()
    onQuietChanged: remeasure.restart()
}
