import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami
import Atom
import Rice
import "../../theme"    // LensPage, StudioGrid, StudioChip: the Theme page's focus, grid and chips

// Atom's Games: the library as the Theme page shows the wallpapers (the user, 2026-12-22: "it needs to look like the
// wallpaper selection for cohesion"): store chips with their counts, the library's tools (Scan for games, Add a game,
// Open Steam), and under them one grid of banners (Steam's library header; a game without one gets a card in its icon's
// colour), as many columns as fit, scrolling under the lens. The focused game's art fills the scene and the caption on
// the left has its logo, play time, last session, Play and Options.
// Keys and pad: LensPage's walk; left from the first column goes to the caption's buttons, right comes back; PgUp/PgDn
// (LT/RT) the store.
LensPage {
    id: gp
    required property var stage
    anchors.fill: parent
    logName: "games"
    unit: stage.unit
    chromeScale: stage.layout.chromeScale
    look: stage.look
    inputMode: stage.input
    active: stage.zone !== "top" && zone === "grid"
    origin: Qt.point(stage.screenObj ? stage.screenObj.virtualX : 0, (stage.screenObj ? stage.screenObj.virtualY : 0) + stage.topGap)
    readonly property var all: {
        gp.stage.home.rev
        const rows = ((gp.stage.home.pages.find(p => p.id === "games") || {}).rows) || []
        const out = []
        for (const r of rows) for (const a of r.items) if (!out.some(x => x.key === a.key)) out.push(a)
        return out.map(a => ({ key: a.key, name: a.name, desc: a.desc, icon: a.icon, model: a.model, row: a.row, roles: a.roles,
                               banner: a.art ? a.art.header : "", hero: a.art ? a.art.hero : "", logo: a.art ? a.art.logo : "",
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
    readonly property var tools: [["refresh", "Scan for games", "Look for games added or removed since."],
                                  ["add", "Add a game", "Opens Steam's library, where games from elsewhere are added."],
                                  ["open_in_new", "Open Steam", "Opens Steam's own window."]]
    property string zone: "grid"            // grid (LensPage's focus) | cap (the caption's buttons: Play, Options)
    property int btn: 0
    firstKey: function () { return games.length ? "games:grid" : "st:all" }
    onPast: (dx, dy) => { if (dy < 0) stage.enterTop(); else if (dx < 0) toCaption() }
    function toCaption() { if (!game) return; btn = 0; zone = "cap" }

    LensLayer { page: gp; part: "glow"; opacity: lib.opacity }
    Item {
        id: lib
        x: gp.stage.side + gp.stage.capWidth + gp.stage.gamesGap
        y: gp.stage.topBarBottom + gp.cd(28)
        width: Math.max(0, gp.width - x - gp.stage.side)
        height: Math.max(0, gp.height - y - gp.stage.hintsReserve)
        opacity: M.clamp((gp.stage.atomT - 0.2) * 1.8)          // (comes in with the caption as the page opens)
        onXChanged: gp.relensSoon()
        readonly property bool tight: width < gp.d(880)         // (no room for the tools' names)
        Row {
            id: chips
            spacing: gp.d(10)
            Repeater {
                model: gp.stores
                StudioChip {
                    required property var modelData
                    required property int index
                    studio: gp
                    fkey: "st:" + modelData.id
                    text: modelData.name
                    count: String(gp.inStore(index).length)
                    chosen: gp.store === index
                    act: "Show"
                    onActivated: gp.setStore(index)
                }
            }
        }
        Row {
            anchors.right: parent.right
            spacing: gp.d(10)
            Repeater {
                model: gp.tools
                StudioChip {
                    required property var modelData
                    required property int index
                    studio: gp
                    fkey: "tool:" + index
                    icon: modelData[0]
                    text: lib.tight ? "" : modelData[1]
                    act: modelData[1]
                    onActivated: gp.tool(index)
                }
            }
        }
        StudioGrid {
            id: grid
            studio: gp
            y: chips.height + gp.d(20)
            width: parent.width
            height: parent.height - y
            fkey: "games:grid"
            base: 380
            aspect: 215 / 460
            pixels: Math.ceil(tileW * (Window.window ? Window.window.devicePixelRatio : 1))
            list: gp.games
            index: gp.at
            act: "Play"
            thumbOf: function (g) { return g.banner }
            tagOf: function (g) { return "" }           // (the caption names it)
            plain: noBanner
            onMoved: i => gp.cur = i
            onActivated: gp.play()
            onMenu: (g, at) => gp.options(at)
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
                x: gp.d(26); spacing: gp.d(18)
                Kirigami.Icon { width: card.height * 0.42; height: width; roundToIconSize: false; source: card.g ? card.g.icon : ""; anchors.verticalCenter: parent.verticalCenter }
                Text { width: card.width - card.height * 0.42 - gp.d(80); text: card.g ? card.g.name : ""; color: "#ffffff"; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                       anchors.verticalCenter: parent.verticalCenter
                       font.family: gp.stage.wideFamily; font.pixelSize: card.height * 0.13; font.variableAxes: gp.stage.wide(112, 680) }
            }
        }
    }
    LensLayer { page: gp; opacity: lib.opacity }

    function setStore(i) {
        store = (i + stores.length) % stores.length
        cur = 0
        grid.toTop()
        if (Shell.debug) console.warn("ATOM games store", stores[store].id, games.length)
    }
    function play() { if (game) gp.stage.launch(game) }
    function options(card) { if (game && game.model) gp.stage.launcher.menu.openFor(card || grid.tileItem(at), game.model, game.row) }
    function tool(i) {
        if (Shell.debug) { console.warn("ATOM games tool", i); return }
        if (i === 0) { gp.stage.shell('python3 "$HOME/.config/plasma-rice/rice.py" launcher-data #scan'); gp.stage.say("Looking for games…"); return }
        Qt.openUrlExternally(i === 1 ? "steam://open/games" : "steam://open/main")          // (Steam's "Add a game" lives in its library)
        gp.stage.launcher.close(true)
    }

    // ---------------------------------------------------------------- what the stage shows of it: the caption, the hints, the scene
    readonly property var caption: {
        const g = game, name = stores[store].name
        if (!g) return { where: ["Games"], name: store ? "Nothing here" : "No games yet", desc: "Install some in Steam, or add one" }
        const hrs = g.played >= 90 ? (Math.round(g.played / 6) / 10) + " h" : g.played > 0 ? g.played + " min" : ""
        const facts = []
        if (hrs) facts.push([hrs, "played"])
        if (g.lastPlayed) facts.push([Qt.formatDate(new Date(g.lastPlayed * 1000), "MMM d"), "last session"])
        facts.push([g.steam ? "Steam" : "Other", "store"])
        return { where: [store ? name : "All games", (at + 1) + " of " + games.length], name: g.name, logo: g.logo || "", facts: facts, acts: [["A", "Play"], ["X", "Options"]] }
    }
    readonly property string does: zone === "cap" ? (btn ? "Options" : "Play") : focused ? focused.act : "Play"
    readonly property var hints: ({ pad: [["✥", "Move"], ["A", does], ["X", "Options"], ["LT RT", "Store"], ["LB RB", "Pages"], ["Y", "Theme"], ["B", "Close"]],
                                    keys: [["← ↑ ↓ →", "Move"], ["Enter", does], ["Menu", "Options"], ["PgUp PgDn", "Store"], ["Tab", "Pages"], ["Esc", "Close"]] })
    function publish() {
        if (!gp.visible || !gp.stage) return
        gp.stage.caption = gp.caption
        gp.stage.hints = gp.hints
        gp.stage.focusItem = game ? { hero: game.hero || "" } : null
        gp.stage.capFocus = zone === "cap" ? btn : -1
    }
    onCaptionChanged: publish()
    onHintsChanged: publish()
    onZoneChanged: publish()
    onBtnChanged: publish()
    function show() {
        gp.stage.pageApi = { act: i => i === 0 ? gp.play() : gp.options(null),
                             save: () => ({ cur: gp.at, store: gp.store }),
                             restore: f => { gp.store = f.store || 0; gp.cur = f.cur || 0 },
                             wheel: dy => { gp.zone = "grid"; grid.wheel(dy / 120 * gp.d(320)) } }
        zone = "grid"
        publish()
        quiet(300)          // (the page comes up under a still pointer)
        focusKey(firstKey(), "jump")
    }
    onVisibleChanged: if (visible) show(); else if (gp.stage) gp.stage.capFocus = -1
    Component.onCompleted: if (visible) Qt.callLater(show)
    Component.onDestruction: if (gp.stage) gp.stage.capFocus = -1
    Connections {
        target: gp.stage
        enabled: gp.visible
        function onPageKey(event) {
            const k = event.key, enter = k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space
            if (k === Qt.Key_PageDown || k === Qt.Key_PageUp) gp.setStore(gp.store + (k === Qt.Key_PageDown ? 1 : -1))
            else if (k === Qt.Key_Menu) gp.options(null)
            else if (gp.zone === "cap") {
                if (k === Qt.Key_Right && gp.btn === 1) gp.zone = "grid"
                else if (k === Qt.Key_Right) gp.btn = 1
                else if (k === Qt.Key_Left) gp.btn = 0
                else if (enter) gp.stage.act(gp.btn)
                else if (k !== Qt.Key_Down) return              // (up: the top bar's)
            }
            else if (k === Qt.Key_Left && gp.focused === grid.focusRegion && gp.at % grid.cols === 0) gp.toCaption()
            else if (k === Qt.Key_Left) gp.move(-1, 0)
            else if (k === Qt.Key_Right) gp.move(1, 0)
            else if (k === Qt.Key_Up) gp.move(0, -1)
            else if (k === Qt.Key_Down) gp.move(0, 1)
            else if (enter) gp.activate()
            else return
            event.accepted = true
        }
    }
}
