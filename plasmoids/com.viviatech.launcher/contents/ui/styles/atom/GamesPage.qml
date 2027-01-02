import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import Atom
import Rice
import "../../lens"     // LensPage, LensGrid, Focusable: the focus that walks a page, and its parts
import "Layout.js" as L

// Atom's Games, drawn in the lab (2027-01-02, the user's pick: "the shelf, in depth"): the art of the game in focus has a place of its
// own, whole (ShelfScene.qml, behind it all), its title on the art's quiet side (GameTitle.qml), and the library on a shelf under it, one
// banner each: a few games stand in the middle, side by side, more of them in rows, a big library scrolls (Layout.js shelf()). On the
// line between them: whose games they are (All, Steam, Other), and the library's tools (Scan for games, Add a game, Open Steam).
// Keys and a pad: LensPage's walk; A plays, X has the options, PgUp/PgDn (LT/RT) the store.
// The pointer: the game it's on is the button. It lights up at once, with Play and Options on it; the title and the art follow once the
// pointer is slow (games it only crosses don't flash by). Nothing moves between the two ways: the title's buttons come and go in place.
LensPage {
    id: gp
    required property var stage
    anchors.fill: parent
    logName: "games"
    unit: stage.unit
    dScale: stage.gamesRoom.k               // (one scale for the whole page: its bars', which have a ceiling)
    look: stage.look
    inputMode: stage.input
    active: stage.zone !== "top"
    origin: Qt.point(stage.screenObj ? stage.screenObj.virtualX + stage.gap.left : 0, (stage.screenObj ? stage.screenObj.virtualY : 0) + stage.topGap)
    readonly property var room: stage.gamesRoom
    readonly property var plan: L.shelf(games.length, room)
    readonly property var all: {
        gp.stage.home.rev
        const rows = ((gp.stage.home.pages.find(p => p.id === "games") || {}).rows) || []
        const out = []
        for (const r of rows) for (const a of r.items) if (!out.some(x => x.key === a.key)) out.push(a)
        return out.map(a => ({ key: a.key, name: a.name, desc: a.desc, icon: a.icon, model: a.model, row: a.row, roles: a.roles, art: a.art || ({}),
                               steam: a.steam !== undefined ? !!a.steam : !!a.art, played: a.played || 0, lastPlayed: a.lastPlayed || a.last || 0 }))
    }
    readonly property var stores: [
        { id: "all", name: "All", desc: "Every game, the last played first." },
        { id: "steam", name: "Steam", desc: "The games Steam has." },
        { id: "other", name: "Other", desc: "Games from anywhere else, and the launchers." },
    ]
    function inStore(i) { return i === 0 ? all : all.filter(g => (i === 1) === g.steam) }
    property int store: 0
    readonly property var games: inStore(store)
    property int cur: 0
    readonly property int at: Math.max(0, Math.min(cur, games.length - 1))
    readonly property var game: games[at] || null
    readonly property bool atShelf: focused === grid.focusRegion
    readonly property var tools: [["refresh", "Scan for games", "Look for games added or removed since."],
                                  ["add", "Add a game", "Opens Steam's library, where games from elsewhere are added."],
                                  ["open_in_new", "Open Steam", "Opens Steam's own window."]]
    firstKey: function () { return games.length ? "games:grid" : "st:all" }
    onPast: (dx, dy) => { if (dy < 0) stage.enterTop() }

    // ---------------------------------------------------------------- the game the title and the art show: the one in focus, a moment later for
    // whoever is on the way to another one (the pointer until it's slow, the art while a key repeats)
    property var titled: null
    property var pictured: null
    function shows(g) { return !!g && !!titled && titled.key === g.key }
    function turnTo(g) { artSoon.stop(); settling.stop(); titled = pictured = g }
    onGamesChanged: {                       // (the same games, read again: what's new of these two)
        const again = was => was ? games.find(g => g.key === was.key) || null : null
        titled = again(titled) || game
        pictured = again(pictured) || game
    }
    property double steppedAt: 0
    property int side: 1                    // which way the last step went
    property int last: 0
    property var trail: []                  // where the pointer has been, the last 150 ms
    readonly property bool mouse: stage.input === "pointer"
    onLastPointerAtChanged: { const t = Date.now(); trail = trail.filter(p => t - p.t < 150).concat([{ x: lastPointerAt.x, y: lastPointerAt.y, t: t }]) }
    onGameChanged: {
        if (!game) { turnTo(null); return }
        side = at >= last ? 1 : -1; last = at
        if (mouse) { settle(); return }
        const t = Date.now(), fast = t - steppedAt < 190
        steppedAt = t
        if (fast) { titled = game; artSoon.restart() } else turnTo(game)
    }
    Timer { id: artSoon; interval: 170; onTriggered: gp.pictured = gp.game }
    Timer { id: settling; interval: 60; onTriggered: gp.settle() }
    function settle() {
        settling.stop()
        if (!game || shows(game)) return
        if (mouse && !grid.hovering && atShelf && titled) {         // gone off the shelf again: back to the one the page is about
            const i = games.findIndex(g => g.key === titled.key)
            if (i >= 0 && grid.isTileSafe(i)) { cur = i; return }
        }
        const t = Date.now(), from = trail.find(p => t - p.t < 150), now = trail[trail.length - 1]
        if (mouse && from && from !== now && Math.hypot(now.x - from.x, now.y - from.y) / Math.max(1, t - from.t) > 0.35 * room.k) { settling.restart(); return }
        turnTo(game)
    }
    onMouseChanged: turnTo(game)            // (the keys take over: what has the focus is it)

    // ---------------------------------------------------------------- the page
    readonly property real came: M.clamp((stage.atomT - 0.1) / 0.75)
    readonly property real cameIn: M.enter(came)
    LensLayer { page: gp; part: "glow"; opacity: gp.ringOn }
    // (with the pointer off everything the ring only says where the keys would go on from)
    property real ringOn: (!mouse || (atShelf ? grid.hovering : !!focused && focused.hovered) ? 1 : 0.3) * cameIn
    Behavior on ringOn { enabled: gp.came >= 1; NumberAnimation { duration: Tokens.ms(160) } }

    GameTitle {
        id: title
        stage: gp.stage
        x: gp.room.side
        stands: gp.room.title + (1 - gp.cameIn) * gp.d(26)
        opacity: gp.cameIn
        acts: gp.atShelf && !!gp.game
        pad: gp.padHints
        onAct: i => gp.stage.act(i)
        game: {
            const g = gp.titled
            if (!g) return { key: "", name: gp.store ? "Nothing here" : "No games yet", said: [[["Install some in Steam, or add one", false]]] }
            const said = []
            if (g.played > 0) said.push([[g.played >= 90 ? (Math.round(g.played / 6) / 10) + " h" : g.played + " min", true], ["played", false]])
            if (g.lastPlayed) said.push([["Last played", false], [gp.ago(g.lastPlayed), true]])
            said.push([[g.steam ? "Steam" : "On this PC", false]])
            return { key: g.key, name: g.name, logo: g.art.logo || "", size: g.art.logoSize || null, said: said }
        }
    }
    function ago(t) {
        const day = d => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime(), then = new Date(t * 1000), n = Math.round((day(gp.stage.now) - day(then)) / 86400000)
        return n <= 0 ? "today" : n === 1 ? "yesterday" : n < 7 ? n + " days ago" : Region.date(then, "d MMM")
    }

    // whose games
    Rectangle {
        id: line
        x: gp.room.side
        y: gp.room.line + (1 - gp.cameIn) * gp.d(26)
        width: segments.width; height: gp.room.lineH; radius: height / 2
        opacity: gp.cameIn
        color: C.alpha(gp.look.surfaceLowest, 0.52)
        onYChanged: gp.relensSoon()
        Rectangle {
            readonly property Item on: (segs.count, segs.itemAt(gp.store))
            x: on ? on.x : 0; width: on ? on.width : 0
            height: parent.height; radius: height / 2
            color: gp.look.fg
            Behavior on x { enabled: gp.came >= 1; NumberAnimation { duration: Tokens.ms(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
            Behavior on width { enabled: gp.came >= 1; NumberAnimation { duration: Tokens.ms(320); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
        }
        Row {
            id: segments
            height: parent.height
            Repeater {
                id: segs
                model: gp.stores
                Focusable {
                    id: seg
                    required property var modelData
                    required property int index
                    readonly property bool chosen: gp.store === index
                    host: gp
                    fkey: "st:" + modelData.id
                    act: "Show"
                    spoken: modelData.name
                    desc: modelData.desc
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: chosen
                    width: words.width + gp.d(36); height: segments.height
                    lensRadius: height / 2; lensGap: gp.d(4)
                    onActivated: gp.setStore(index)
                    Row {
                        id: words
                        anchors.centerIn: parent
                        spacing: gp.d(8)
                        Text { text: seg.modelData.name; color: seg.ink; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gp.d(16) }
                        Text { text: gp.inStore(seg.index).length; color: seg.ink; opacity: 0.7; font.family: Tokens.font.ui; font.pixelSize: gp.d(16); font.features: ({ "tnum": 1 }) }
                    }
                    property color ink: chosen ? gp.look.surfaceLowest : hovered ? gp.look.fg : gp.look.fgDim
                    Behavior on ink { ColorAnimation { duration: Tokens.ms(200) } }
                }
            }
        }
    }
    // the library's tools; the one you're on says its name
    Row {
        id: toolRow
        x: gp.room.side + gp.room.width - width + gp.d(11)
        y: line.y
        height: gp.room.lineH
        opacity: gp.cameIn
        Repeater {
            id: toolItems
            model: gp.tools
            Focusable {
                id: tool
                required property var modelData
                required property int index
                host: gp
                fkey: "tool:" + index
                act: modelData[1]
                spoken: modelData[1]
                desc: modelData[2]
                width: height; height: toolRow.height
                lensRadius: height / 2; lensGap: gp.d(2)
                onActivated: gp.tool(index)
                Rectangle { anchors.fill: parent; radius: height / 2; color: gp.look.fg; opacity: tool.hovered ? 0.14 : 0; Behavior on opacity { NumberAnimation { duration: Tokens.ms(160) } } }
                Text { anchors.centerIn: parent; text: tool.modelData[0]; color: gp.look.fg; font.family: Tokens.font.icons; font.pixelSize: gp.d(22) }
            }
        }
    }
    Text {
        readonly property var on: { for (let i = 0; i < toolItems.count; i++) { const t = toolItems.itemAt(i); if (t && (gp.mouse ? t.hovered : t.focused)) return t } return null }
        property string said: ""
        readonly property string says: gp.stage.news || (on ? on.modelData[1] : "")         // (or what one of them is doing)
        onSaysChanged: if (says) said = says
        anchors.right: toolRow.left; anchors.rightMargin: gp.d(8)
        anchors.verticalCenter: toolRow.verticalCenter
        text: said
        color: gp.look.fg
        opacity: says ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.ms(160) } }
        font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: gp.d(15)
    }

    LensGrid {
        id: grid
        host: gp
        x: gp.room.side
        y: gp.room.top + gp.plan.top - edge
        width: gp.room.width
        height: gp.room.top + gp.room.height - y
        fkey: "games:grid"
        plan: gp.plan
        pixels: Math.ceil(tileW * (Window.window ? Window.window.devicePixelRatio : 1))
        list: gp.games
        index: gp.at
        act: "Play"
        arrival: Math.min(gp.came, anew)
        property real anew: 1               // (another store's games come up as the page's do)
        NumberAnimation { id: renewed; target: grid; property: "anew"; from: 0; to: 1; duration: Tokens.ms(420) }
        function renew() { renewed.restart() }
        thumbOf: function (g) { return g.art.header || "" }
        tagOf: function (g) { return "" }           // (the title names it)
        plain: noBanner
        does: canDo
        onMoved: i => gp.cur = i
        onActivated: it => gp.play(it)
        onMenu: (g, at) => gp.options(at)
        onHoveringChanged: if (!hovering) gp.settle()
    }
    Component {             // Play and Options, on the game the pointer is on
        id: canDo
        Item {
            id: can
            Row {
                anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: gp.d(12)
                spacing: gp.d(8)
                Rectangle {
                    width: gp.d(44); height: width; radius: width / 2
                    color: Qt.rgba(0, 0, 0, more.containsMouse ? 0.86 : 0.62)
                    Text { anchors.centerIn: parent; text: "more_horiz"; color: "#ffffff"; font.family: Tokens.font.icons; font.pixelSize: gp.d(26) }
                    MouseArea { id: more; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: gp.options(can.parent.card) }
                }
                Rectangle {     // (the whole game is the button: this says so)
                    width: gp.d(44); height: width; radius: width / 2
                    color: gp.look.primary
                    Text { anchors.centerIn: parent; text: "play_arrow"; color: gp.look.primaryInk; font.family: Tokens.font.icons; font.pixelSize: gp.d(26); font.variableAxes: ({ "FILL": 1 }); renderType: Text.NativeRendering }      // (the other rendering shows the glyph's inner line)
                }
            }
        }
    }
    Component {
        id: noBanner
        Rectangle {
            id: card
            readonly property var g: parent ? parent.it : null
            radius: gp.d(14)
            color: C.mix(C.appTint(colours, gp.look.primary), "#000000", 0.45)
            ImagePalette { id: colours; source: card.g ? card.g.icon : "" }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: card.width * 0.07; spacing: card.width * 0.05
                Kirigami.Icon { width: card.height * 0.42; height: width; roundToIconSize: false; source: card.g ? card.g.icon : ""; anchors.verticalCenter: parent.verticalCenter }
                Text { width: card.width * 0.81 - card.height * 0.42; text: card.g ? card.g.name : ""; color: "#ffffff"; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                       anchors.verticalCenter: parent.verticalCenter
                       font.family: gp.stage.wideFamily; font.pixelSize: card.height * 0.13; font.variableAxes: gp.stage.wide(112, 680) }
            }
        }
    }
    LensLayer { page: gp; opacity: gp.ringOn }

    function setStore(i) {
        store = (i + stores.length) % stores.length
        cur = 0
        grid.toTop()
        grid.renew()
        if (Shell.debug) console.warn("ATOM games store", stores[store].id, games.length, "rows of", plan.cols, plan.scrolls ? "scrolling" : "whole")
    }
    function play(it) {
        const g = it || game
        if (!g) return
        if (Shell.debug) { console.warn("ATOM games play", g.name); return }
        gp.stage.launch(g)
    }
    function options(card) {
        if (!game || !game.model) return
        if (Shell.debug) console.warn("ATOM games options", game.name)
        gp.stage.launcher.menu.openFor(card || grid.tileItem(at), game.model, game.row)
    }
    function tool(i) {
        if (Shell.debug) { console.warn("ATOM games tool", i); return }
        if (i === 0) { gp.stage.shell('python3 "$HOME/.config/plasma-rice/rice.py" launcher-data #scan'); gp.stage.say("Looking for games…"); return }
        Qt.openUrlExternally(i === 1 ? "steam://open/games" : "steam://open/main")          // (Steam's "Add a game" lives in its library)
        gp.stage.launcher.close(true)
    }

    // ---------------------------------------------------------------- what the stage shows of it: the words for a screen reader, the hints, the scene
    readonly property var caption: {
        const g = game, name = stores[store].name
        if (!g) return { where: ["Games"], name: store ? "Nothing here" : "No games yet", desc: "Install some in Steam, or add one" }
        return { where: [store ? name : "All games", (at + 1) + " of " + games.length], name: g.name }
    }
    readonly property var scene: {
        const a = pictured ? pictured.art : null
        return { shelf: a && a.hero ? { art: a.hero, near: a.near || "", light: a.light || null } : null }
    }
    // (the title says what A and X do with a game)
    readonly property string does: atShelf || !focused ? "" : focused.act
    readonly property var hints: ({ pad: [["✥", "Move"]].concat(does ? [["A", does]] : [], [["LT RT", "Store"], ["LB RB", "Pages"], ["Y", "Customize"], ["B", "Close"]]),
                                    keys: [["← ↑ ↓ →", "Move"]].concat(does ? [["Enter", does]] : [], [["PgUp PgDn", "Store"], ["Tab", "Pages"], ["Esc", "Close"]]) })
    function publish() {
        if (!gp.visible || !gp.stage) return
        gp.stage.caption = gp.caption
        gp.stage.hints = gp.hints
        gp.stage.sceneSide = gp.side
        gp.stage.focusItem = gp.scene
        gp.stage.gazeX = gp.games.length > 1 ? (grid.across(gp.at) - 0.5) * 1.4 : 0
    }
    onCaptionChanged: publish()
    onHintsChanged: publish()
    onSceneChanged: publish()
    onPlanChanged: publish()
    function show() {
        gp.stage.pageApi = { act: i => i === 0 ? gp.play() : gp.options(null),
                             save: () => ({ cur: gp.at, store: gp.store }),
                             restore: f => { gp.store = f.store || 0; gp.cur = f.cur || 0 },
                             wheel: dy => grid.wheel(dy / 120 * grid.cellH) }
        publish()
        quiet(300)          // (the page comes up under a still pointer)
        focusKey(firstKey(), "jump")
        turnTo(game)
    }
    onVisibleChanged: if (visible) show()
    Component.onCompleted: if (visible) Qt.callLater(show)
    Connections {
        target: gp.stage
        enabled: gp.visible
        function onPageKey(event) {
            const k = event.key, enter = k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space
            if (k === Qt.Key_PageDown || k === Qt.Key_PageUp) gp.setStore(gp.store + (k === Qt.Key_PageDown ? 1 : -1))
            else if (k === Qt.Key_Menu) gp.options(null)
            else if (k === Qt.Key_Left || k === Qt.Key_Right) {
                const dx = k === Qt.Key_Left ? -1 : 1
                if (gp.atShelf) { gp.quiet(450); grid.focusRegion.step(dx, 0) } else gp.move(dx, 0)       // (a row ends where it ends)
            }
            else if (k === Qt.Key_Up) gp.move(0, -1)
            else if (k === Qt.Key_Down) gp.move(0, 1)
            else if (enter) gp.activate()
            else return
            event.accepted = true
        }
    }
}
