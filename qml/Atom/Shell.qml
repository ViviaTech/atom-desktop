pragma Singleton
import QtQuick
import Atom.Native
import Rice
import "drawer.js" as Drawer

// The rice shell's switchboard: which panel is open, on which screen, and the island it grew from.
// Bar widgets (islands) ask for panels; each screen's host (com.viviatech.shell) draws them on its sheet.
// plasmashell loads every widget in one QML engine and Atom is imported by URI (QML_IMPORT_PATH), so
// this is one object for all of them. Plain data only crosses here (strings, numbers, plain objects):
// widgets load Rice from their own paths, so their Rice types never match the host's.
//
//   Shell.toggle("calendar", Screen.name, island.globalRect())       Shell.kind, Shell.screen, Shell.anchor
QtObject {
    id: shell

    // What can open, by its kind: the surfaces with windows of their own, and on the sheet (SheetWindow) the panels that the add-ons
    // which are on bring (Rice Things, "panel"; Atom's own are in panels/, their addon.json beside them). A panel is { key, name, file,
    // keys, alone, ... } (atom/addons/kinds.py); one with no file is drawn by a widget of the taskbar (portal(), below).
    // `pad`: a controller drives it as the keys do.
    readonly property var surfaces: ({ launcher: { name: "Launcher", pad: true }, power: { name: "Power", pad: true }, gamemenu: { name: "Game menu" },
                                       customize: { name: "Customize", pad: true } })
    readonly property var panels: {
        const out = {}
        for (const t of Prefs.things("panel")) out[t.key] = t
        return Object.assign({}, lent, out)
    }
    readonly property url portalUrl: Qt.resolvedUrl("panels/Portal.qml")
    // where a panel's QML is: a widget on that screen's bar that draws it has the say
    function urlOf(k, scr) {
        const p = panels[k]
        return !p ? "" : portals[scr + "/" + k] ? portalUrl : p.url || Things.url(p)
    }
    // ... and a panel no add-on declares: a widget's own popup (Rice/PortalHost.qml), a test's
    property var lent: ({})
    function registerPanel(k, url, name) {
        if (!k || k in panels) return
        lent = Object.assign({}, lent, { [k]: { key: k, name: name || "", url: url || "" } })
    }
    function optionsOf(k) { const p = panels[k]; return p && p.options ? Prefs.optionsOf(p) : ({}) }
    // Its name in words (its window's title: what a screen reader says as it opens)
    function nameOf(k) { const p = surfaces[k] || panels[k]; return p ? p.name : "" }
    function setName(k, name) { if (name && lent[k] && !lent[k].name) lent = Object.assign({}, lent, { [k]: Object.assign({}, lent[k], { name: name }) }) }
    // Neither opens by the pointer resting on its island while another is open, nor gives way to that one
    function alone(k) { return k in surfaces || !!(panels[k] && panels[k].alone) }
    // The screen a kind can open on: `scr`, or for one that only a widget draws, one where that is ("": nowhere)
    function screenFor(k, scr) {
        if (k in surfaces) return scr
        if (!panels[k]) return ""
        if (urlOf(k, scr)) return scr
        const key = Object.keys(portals).find(p => p.slice(p.indexOf("/") + 1) === k)
        return key ? key.slice(0, key.indexOf("/")) : ""
    }

    onPanelsChanged: if (kind && !(kind in surfaces) && !(kind in panels)) close()      // (its add-on was switched off)

    // the open panel ("" = none), the screen it's on, the island it grew from ({ x, y, width, height },
    // global logical px) and anything the panel was opened with (e.g. the notification group to show)
    property string kind: ""
    property string screen: ""
    property var anchor: null
    property var args: ({})
    readonly property bool busy: kind !== ""
    property double padOpened: 0            // when the pad's Guide last asked for the launcher (bin/pad.py says so just before)
    property double lastLauncherDataAt: 0   // throttle rice.py launcher-data refreshes across screens (60 s)
    property var launcherHost: null         // first bar's launcher applet owns Kicker RootModel, HomeModel & lazy RunnerModel
    property double lastWeatherAt: 0        // throttle desk weather.py refreshes across screens
    property string launcherPage: "home"    // the page the launcher was left on ("home", "apps", "games")
    property double lastAgendaAt: 0         // throttle clock agenda.py refreshes across screens
    property bool debug: false              // tests: log every transition (console.warn "ATOM")
    property bool dry: debug                // ...and what would act is only said, not done (off in a test whose home is its own)
    property bool standInRadios: false      // tests: NetworkManager and BlueZ are the test's own (tools/nested/radios.py): they really run
    property bool quitting: false
    property Connections appWatch: Connections { target: Qt.application; function onAboutToQuit() { shell.quitting = true } }
    property string styleOverride: ""       // tests: the nested session's launcher style (its config's atom-test-style)
    signal refocus()                        // launcher applet popup collapsed after Meta: re-claim Stage's keyboard focus

    // The bar's islands live on ONE screen at a time; KWin's rice_islands script picks it and fades the bars
    // (kwin/rice_islands), and says so over D-Bus (Atom.Native Bus, topic "bar"): `screen` holds the islands
    // ("" = none, every screen fullscreen), `covered` lists the screens a fullscreen window covers, `pointer`
    // is the pointer's screen, `every` says that each screen's islands show (taskbar.follow off): `screen` is then
    // only where things open. null until KWin has spoken (a bar then counts as shown, as before).
    // Kept apart from Bus.state and changed only when KWin says something new: bound to Bus.state, it was
    // remade on ANY key's change ("cover" too), waking every barShown() on every bar, and the launcher
    // following the pointer (onBarChanged -> Shell.open -> updateCover -> Bus.set) wrote to the state from
    // inside bar's own update: a binding loop.
    readonly property var bar: barState
    property var barState: null
    property Connections barWatch: Connections {
        target: Bus
        function onMessage(topic, data) {
            if (topic === "bar") shell.takeBar(data)
            else if (topic === "screens") shell.takeScreens(data)
            else if (topic === "open" && data && data.panel) shell.open(data.panel, data.screen || shell.home((Qt.application.screens[0] || {}).name), null, data.args)       // (`atom open`, `atom customize`)
        }
    }
    function takeBar(v) {
        const next = v ?? null
        if (JSON.stringify(next) !== JSON.stringify(barState)) barState = next
    }
    // Every screen is dark (bin/displayd.py says so on the topic "screens", and again to a plasmashell that starts): what repeats rests and
    // is read once as one wakes. Not part of barShown(): what stands in for a bar that isn't there (FloorWindow) reads that the other way round.
    property bool screensOff: false
    function takeScreens(v) {
        const off = !!v && v.off === true
        if (off === screensOff) return
        screensOff = off
        if (debug) console.warn("ATOM screens", off ? "off" : "on")
    }
    Component.onCompleted: { takeBar(Bus.get("bar")); takeScreens(Bus.get("screens")); updateCover(); screenCount = Qt.application.screens.length }
    function barShown(screenName) {
        if (!bar || bar.screen === screenName) return true
        return !!bar.every && [].concat(bar.covered || [], bar.cover || []).indexOf(screenName) < 0
    }
    // the launcher (not the search-only finder) or the power page has this screen: what's under them (the bar's
    // docked look, its floor) holds still, else it flips as the launcher minimizes the screen's windows
    function holdsScreen(screenName) {
        return kind === "power"
            || (kind !== "customize" && screen === screenName && ((kind === "launcher" && !(args && args.searchOnly))
                                                                  || (!!under && under.kind === "launcher")))
    }
    // the page that has others of Atom's surfaces up to be looked at (the Customize page, in its picture): those take no keys
    readonly property bool looking: kind === "customize"
    // the screen the shell's things open on (the launcher, the clipboard, notification cards): where the
    // islands are, else the active window's screen, else `fallback`
    function home(fallback) { return (bar && bar.screen) || Windows.activeScreen || fallback || "" }
    // A screen where something may be wanted any moment: the pointer's (KWin says so as soon as it crosses over),
    // the islands' and the active window's; every screen until KWin has spoken. Surfaces that only answer there
    // stay unmapped elsewhere: each costs a render thread and its buffers.
    function near(screenName) {
        return !bar || !bar.pointer || bar.pointer === screenName || bar.screen === screenName
            || Windows.activeScreen === screenName
    }
    onBarChanged: if (debug) console.warn("ATOM bar", JSON.stringify(bar))
    // one set of pins on every bar (Glimpse): the last list a bar changed to, the others follow
    property var pins: null
    // the system stats' last three minutes (sysstats), handed from bar to bar as the islands move
    property var stats: null
    // and what other meters keep of theirs, by name (plain: nothing is told when it changes)
    readonly property var meters: ({})
    // the GPUs the system stats found ({found, memo}: bin/gpus.py's answer and what was read of each), shared by
    // every bar: found once, and the bar that gets the islands reads on where the last one stopped
    property var gpus: null
    function logIsland(key, r) {
        const at = key.indexOf("/")
        console.warn("ATOM island", key.slice(at + 1), "at", Math.round(r.x + r.width / 2), Math.round(r.y + r.height / 2), "on", key.slice(0, at))
    }
    onDebugChanged: if (debug) for (const key in islands) logIsland(key, islands[key])
    // The screens the shell's own full-screen surfaces cover: the launcher's (not its search-only finder, which
    // leaves the screen be). KWin's rice_islands script reads it (Bus Peek "cover") as it does a fullscreen
    // window: the bar's islands get out of the way, to another screen, as they do for a game. And the one screen
    // whose bar must show wherever the pointer goes (`pin`): the Customize page's.
    // `every`: the islands on every screen (taskbar.follow off). `edges`: where Atom's taskbars are (screen -> its edges): the app drawer's
    // window looks like one to KWin.
    function updateCover() {
        const home = kind === "launcher" ? { screen: screen, args: args } : under && under.kind === "launcher" && kind !== "customize" ? under : null
        const on = home && home.screen && !(home.args && home.args.searchOnly)
        const next = { screens: on ? [home.screen] : [], pin: kind === "customize" ? screen : "", every: !follow, edges: {} }
        for (const b of Object.values(barEdges)) next.edges[b.screen] = (next.edges[b.screen] || []).concat([b.edge]).sort()
        const now = Bus.get("cover")
        if (JSON.stringify({ screens: now && now.screens ? now.screens : [], pin: now && now.pin ? now.pin : "", every: !!(now && now.every), edges: now && now.edges ? now.edges : {} }) !== JSON.stringify(next))
            Bus.set("cover", next)
    }
    readonly property bool follow: Prefs.get("taskbar.follow")
    onFollowChanged: updateCover()
    onBarEdgesChanged: updateCover()
    onScreenChanged: updateCover()
    onArgsChanged: updateCover()
    onKindChanged: {
        updateCover()
        if (debug) console.warn("ATOM shell kind", JSON.stringify(kind), "screen", screen, Date.now() % 100000)
        // a game controller drives the full-screen ones as the keyboard does (Atom.Native Gamepad: read only
        // while one of them is open, never while a game is)
        Gamepad.active = !!(surfaces[kind] || {}).pad
        if (kind !== "customize") { behind = null; barPreview = "" }         // (`looking` may not have heard of it yet)
    }

    // The shell's surfaces (sheet, power overlay, game menu: ScreenSurfaces), ONE set per screen, owned here and
    // not by a bar (docs/taskbar/README.md R8: a screen with no bar or with two still has one of each). Made once a
    // host asks (host(): the Atom bar, the shell's host widget on a KDE panel), so a widget that only reads the Shell
    // (tests, the desk) makes no windows. Screens come and go one by one: the others keep theirs.
    // `corona`: Plasma's own, from the widget that asks (the desktop's right-click menu goes by it: DeskMenu).
    property bool hosting: false
    function host(corona) {
        DeskMenu.start(corona)
        if (shell.hosting)
            return
        shell.hosting = true
        shell.syncScreens()
        LogoutPrompt.active = true
        IconWatch.active = true
        Announce.start()
        Hotkeys.start()
        Welcome.start()
    }
    // KDE's log-out screen was asked for (Ctrl+Alt+Del, the PC's power button, a program): the power page, on the action it
    // was asked for ("" = just the page). Over the launcher when that's open. While it's open already, it only moves there.
    function prompted(what) {
        if (debug) console.warn("ATOM power asked", JSON.stringify(what))
        if (kind === "power" && !what) return
        open("power", (kind === "launcher" || kind === "power") && screen ? screen : home((bar && bar.pointer) || (Qt.application.screens[0] || {}).name),
             null, { pick: what })
    }
    property Connections promptWatch: Connections { target: LogoutPrompt; function onRequested(what) { shell.prompted(what) } }
    property ListModel screenList: ListModel {}         // {name}
    function syncScreens() {
        if (!shell.hosting)
            return
        const names = Array.prototype.slice.call(Qt.application.screens).map(s => s.name).filter(n => !!n)
        for (let i = shell.screenList.count - 1; i >= 0; i--)
            if (names.indexOf(shell.screenList.get(i).name) < 0)
                shell.screenList.remove(i)
        for (const n of names) {
            let had = false
            for (let i = 0; i < shell.screenList.count && !had; i++)
                had = shell.screenList.get(i).name === n
            if (!had)
                shell.screenList.append({ name: n })
        }
        // what was open on a screen that's gone went with it: nothing of it waits there, to come back by itself with the screen
        if (names.length && shell.kind && shell.screen && names.indexOf(shell.screen) < 0) {
            if (shell.debug) console.warn("ATOM", shell.kind, "went with its screen", shell.screen)
            shell.behind = null
            shell.barPreview = ""
            shell.posed = shell.pictured = ""
            shell.close(shell.kind, true)
        }
    }
    property Connections screensWatch: Connections {
        target: Qt.application
        function onScreensChanged() {
            shell.syncScreens()
            const n = Qt.application.screens.length
            if (n < shell.screenCount) shell.tidy.restart()
            shell.screenCount = n
        }
    }
    // A screen left: what drew on it is let go of once everything has settled (the last one to go starts the wait again)
    property int screenCount: 0
    property Timer tidy: Timer {
        interval: 6000
        onTriggered: {
            Memory.trim()
            if (shell.debug) console.warn("ATOM tidied after a screen left")
        }
    }
    property Instantiator hosts: Instantiator {
        model: shell.screenList
        // gone as plasmashell quits, while everything they use still exists (else their bindings run on in the
        // engine's teardown: thousands of TypeErrors from the keyboard's keys)
        active: !shell.quitting
        delegate: ScreenSurfaces {}
    }

    // the click that closed a panel (the sheet lost focus to the bar) must not open it again
    property string closedKind: ""
    property string closedScreen: ""
    property double closedAt: 0

    // A surface kept open beneath the current one: the launcher under the power page opened from it (its power
    // button), the game menu under the launcher or the power page opened from it. Dismissing the one on top
    // returns to it, as it was; an action run (close(k, true): an app launched, the session's action) closes both.
    property var under: null                // { kind, screen, args } or null
    // `anchorRect`: what a panel grows out of (none: its own island there, or the system's glyphs).
    function open(k, scr, anchorRect, a) {
        hoverWait.stop()
        const at = screenFor(k, scr || "")
        if (!at && scr) { console.warn("Atom: nothing opens as", JSON.stringify(k), "here"); return }
        if (at !== (scr || "")) { scr = at; anchorRect = null }
        if (!anchorRect && !alone(k)) anchorRect = island(k, scr) ?? statusIsland(scr)
        // kind last: it's the one hosts react to, the rest is read then. The screen just before it: a
        // panel moving to another screen (the launcher follows the pointer) keeps its kind, so the new
        // screen's host reacts to the screen and must find the anchor and args already there
        if (k === "power" && kind === "launcher" && (scr || "") === screen && !(args && args.searchOnly))
            under = { kind: kind, screen: screen, args: args }      // (first: the launcher never sees itself go)
        else if (k === "customize" && kind === "launcher" && (scr || "") === screen && !(args && args.searchOnly))
            under = { kind: kind, screen: screen, args: args }      // (its layer lifts off with the rest: it never closes first)
        else if ((k === "launcher" || k === "power") && kind === "gamemenu")
            under = { kind: kind, screen: screen, args: args }      // (Game Keeper's game menu: B brings you back to it)
        else if (k !== kind) under = null
        anchor = anchorRect || null
        args = a || ({})
        screen = scr || ""
        kind = k
    }
    function close(k, all) {
        if (k && k !== kind) return
        hoverWait.stop()
        if (kind) {
            closedKind = kind
            closedScreen = screen
            closedAt = Date.now()
        }
        const u = looking ? null : under    // (what was up only to be looked at goes with it)
        if (u && !all) {        // back to what was beneath (kind before `under` goes: it never looks closed)
            anchor = null
            args = u.args
            screen = u.screen
            kind = u.kind
            under = null
            return
        }
        under = null
        kind = ""
    }
    // What a panel does to this computer (`who`: the panel). A test session only says so, unless it has a stand-in of its own for that
    // (`real`): there it would be the person's real one.
    function act(who, what, does, real) {
        if (debug) console.warn("ATOM", who, "run", what)
        if (!dry || real) does()
    }
    // Atom Settings, on a page ("kcm_bluetooth", "atom_keys"; "": where it opens by itself). By its path: the session's PATH may not have it.
    function settings(page) {
        const who = kind || "shell"
        close()
        act(who, page ? "settings " + page : "settings", () => sh.exec("settings", [sh.home + "/.config/plasma-rice/bin/systemsettings"].concat(page ? [page] : [])))
    }
    property RiceShell sh: RiceShell {}

    // The Customize page, at a place of it (["taskbar"], ["taskbar", an island or a widget]; [] or nothing: the desktop taken apart). `bar`:
    // which taskbar's, by its id, where a screen has two
    function customize(at, scr, bar) { open("customize", scr || home(""), null, { at: at || [], bar: bar || 0 }) }
    // ...and what it has up to be looked at in its picture: the launcher (`under` it, as under the power page) and a panel or "keyboard"
    // ({ kind, screen })
    property var behind: null
    function show(k) {
        if (!looking) return
        if (!under) under = { kind: "launcher", screen: screen, args: ({}) }
        behind = { kind: k, screen: screen }
    }
    // The screen whose desktop the page (customize/Page.qml) shows in its place ("": none). Its picture is drawn by the
    // page, so the desktop there does without its own, and what's opened behind it is only looked at.
    property string posed: ""
    // ...and the screen it shows: that one, or another picked on it, whose desktop stays as it is
    property string pictured: ""
    // While Customize is on a sheet about one state of the taskbar ("free" on Material, "docked" on "When a window
    // touches it"), the pictured screen's bar shows that state ("": its real live state).
    property string barPreview: ""
    property string dropped: ""                 // the desktop's widget somebody just put somewhere in that picture: its window goes there as it is, without a fade
    onDroppedChanged: if (dropped) rests.restart()
    property Timer rests: Timer { interval: 2500; onTriggered: shell.dropped = "" }
    // KWin draws liquid glass on that screen, over what's really behind it; not while the Customize page shows it: a picture of a window
    // hasn't got what KWin adds, so there the glass is drawn over the wallpaper
    function liveGlass(screenName) { return LiveGlass.available && posed !== screenName && pictured !== screenName }
    // ...and where KWin blurs what's behind the shell's windows there (WindowBlur): [{ by, layer, screen, shapes: on it }]
    property var blurs: []
    function setBlur(by, layer, shapes, screen) {
        const rest = blurs.filter(b => b.by !== by)
        if (shapes.length || rest.length !== blurs.length) blurs = shapes.length ? rest.concat([{ by: by, layer: layer, screen: screen, shapes: shapes }]) : rest
    }
    function toggle(k, scr, anchorRect, a) {
        scr = screenFor(k, scr) || scr
        if (debug) console.warn("ATOM toggle", k, "open:", kind, "closed", Date.now() - closedAt, "ms ago:", closedKind)
        if (kind === k && screen === scr) {
            // (the pointer went to this island to click it and the open panel was quicker, moving there by itself: the click
            // meant "open", so it stays)
            if (Date.now() - followedAt > 600) close()
            return
        }
        if (closedKind === k && closedScreen === scr && Date.now() - closedAt < 300) return
        open(k, scr, anchorRect, a)
    }
    // while a panel is open, pointing at another island on the same screen moves the sheet there
    // (menu-bar style) once the pointer rests on it a moment: crossing islands on the way to another one
    // (or off the bar) no longer flicks through their panels. Islands call unhover when the pointer leaves.
    // The launcher, fullscreen, never follows the pointer.
    function hover(k, scr, anchorRect, a) {
        if (!kind || alone(kind) || alone(k) || kind === k || screen !== scr) { hoverWait.stop(); return }
        hoverNext = { k: k, scr: scr, anchor: anchorRect, args: a }
        hoverWait.restart()
    }
    function unhover(k, scr) {
        const n = hoverNext
        if (hoverWait.running && n && n.k === k && n.scr === scr) hoverWait.stop()
    }
    property double followedAt: 0           // when the panel last moved to an island because the pointer rested there
    property var hoverNext: null            // { k, scr, anchor, args } of the island the pointer rests on
    property Timer hoverWait: Timer {
        interval: 70
        onTriggered: {
            const n = shell.hoverNext
            if (n && shell.kind && !shell.alone(shell.kind) && shell.kind !== n.k && shell.screen === n.scr) {
                shell.open(n.k, n.scr, n.anchor, n.args)
                shell.followedAt = Date.now()
            }
        }
    }
    // portals: a bar widget whose popup content is its own (its data lives there) registers it here, per
    // screen, while it's shown there (Rice/PortalHost.qml does it); panels/Portal.qml makes it on the sheet, in the
    // widget's own context. Two widgets of a kind on a screen: the last to come has it, the other gets it back.
    property var portals: ({})              // "<screen>/<kind>" -> the content's Component
    property var portalHosts: ({})          // the same key -> every Component registered for it, the last one on top
    function setPortals(key, list) {
        portalHosts[key] = list
        const next = Object.assign({}, portals)
        if (list.length) next[key] = list[list.length - 1]
        else delete next[key]
        portals = next
    }
    function portal(scr, k, component) {
        if (!scr || !k || !component) return
        registerPanel(k)
        const key = scr + "/" + k
        setPortals(key, (portalHosts[key] || []).filter(c => c && c !== component).concat([component]))
    }
    function unportal(scr, k, component) {
        const key = scr + "/" + k
        if (portalHosts[key]) setPortals(key, portalHosts[key].filter(c => c && c !== component))
    }

    // islands on the bars, so a host can grow something out of one without being asked (a notification
    // out of the status island): key "<screen>/<kind>" -> { x, y, width, height } (global logical px)
    property var islands: ({})
    function place(k, scr, r) {
        const key = scr + "/" + k
        const old = islands[key]
        if (old && old.x === r.x && old.y === r.y && old.width === r.width && old.height === r.height) return
        const next = Object.assign({}, islands)
        next[key] = { x: r.x, y: r.y, width: r.width, height: r.height }
        islands = next
        if (debug) logIsland(key, r)
    }
    // A bar laid its islands out again (or was pushed down by the app drawer): each says where it is now, once that has settled
    property int laid: 0
    function moved() { movedWait.restart() }
    property Timer movedWait: Timer { interval: 150; onTriggered: shell.laid++ }
    function forget(k, scr) {
        const key = scr + "/" + k
        if (!(key in islands)) return
        const next = Object.assign({}, islands)
        delete next[key]
        islands = next
    }
    function island(k, scr) { return islands[scr + "/" + k] ?? null }
    // The bars standing on a side of a screen (bar id -> { screen, edge: "left" | "right", x, y, width, height }, global
    // logical px): what grows out of one of their islands stands beside the bar, not over it. A bar that lies along the
    // top or the bottom isn't here.
    property var sideBars: ({})
    function setSideBar(id, b) {
        const old = sideBars[id]
        if (!b && !old || b && old && ["screen", "edge", "x", "y", "width", "height"].every(k => old[k] === b[k])) return
        const next = Object.assign({}, sideBars)
        if (b) next[id] = b
        else delete next[id]
        sideBars = next
    }
    // The edges that have a taskbar (bar id -> { screen, edge, room }; room: what it keeps free of windows there, 0 for one that
    // hides). The app drawer is never on one of those.
    property var barEdges: ({})
    function setBarEdge(id, b) {
        const old = barEdges[id]
        if (!b && !old || b && old && ["screen", "edge", "room"].every(k => old[k] === b[k])) return
        const next = Object.assign({}, barEdges)
        if (b) next[id] = b
        else delete next[id]
        barEdges = next
    }
    // The edge a screen's app drawer stands on: `wish` (the setting strip.edge), or where a taskbar has that the one across
    // from it, or any that's left ("": every edge has one). own: the edge of the taskbar that asks, when it isn't Atom's
    function drawerEdge(scr, wish, own) { return Drawer.edge(wish, Object.values(barEdges).filter(b => b.screen === scr).map(b => b.edge).concat(own ? [own] : [])) }
    // The room the taskbars along the top and the bottom of a screen take
    function barRoom(scr) {
        const of = e => Math.max(0, ...Object.values(barEdges).filter(b => b.screen === scr && b.edge === e).map(b => b.room))
        return { top: of("top"), bottom: of("bottom") }
    }
    // What the app drawer takes of a screen, on each of its sides (the launcher leaves it that)
    function drawerRoom(s) { return Drawer.gaps(s ? island("strip", s.name) : null, s) }
    // the side bar a spot is on (a rect in global logical px), or null
    function sideBarAt(r, scr) {
        if (!r) return null
        const cx = r.x + r.width / 2, cy = r.y + r.height / 2
        return Object.values(sideBars).find(b => b.screen === scr && cx >= b.x && cx <= b.x + b.width && cy >= b.y && cy <= b.y + b.height) ?? null
    }
    // The open panel on a screen (screen -> the rect it comes to rest at, global logical px): what stands on the desktop
    // there steps aside.
    property var sheets: ({})
    function setSheet(scr, r) {
        if (!r && !sheets[scr]) return
        const next = Object.assign({}, sheets)
        if (r) next[scr] = r
        else delete next[scr]
        sheets = next
    }
    function underSheet(r, scr) { return shell.over(sheets[scr], r) }
    function underNews(r, scr) { return shell.over(cards[scr], r) }           // (the cards themselves, over a spot anywhere)
    function over(s, r) { return !!s && !!r && s.x < r.x + r.width && r.x < s.x + s.width && s.y < r.y + r.height && r.y < s.y + s.height }
    // Where a screen's notification cards are (screen -> a rect in global logical pixels; none: no entry), and whether they
    // sit over an item's spot on the bar: a hint there would come up under them, half of it showing.
    property var cards: ({})
    function setCards(scr, r) {
        const old = cards[scr]
        if (!r && !old || r && old && r.x === old.x && r.y === old.y && r.width === old.width && r.height === old.height) return
        const next = Object.assign({}, cards)
        if (r) next[scr] = r
        else delete next[scr]
        cards = next
    }
    function underCards(item, scr) {
        const c = cards[scr]
        if (!c || !item || !item.visible) return false
        const r = rectOf(item, 0, 0, item.width, item.height), room = 140      // (a hint is centred on its item, about this wide each way)
        if (sideBarAt(r, scr)) return r.y - 30 < c.y + c.height && c.y < r.y + r.height + 30       // (beside it, on a bar at the side)
        return r.x - room < c.x + c.width && c.x < r.x + r.width + room && Math.abs(r.y - (c.y + c.height)) < 200
    }
    // KDE's own widgets on a screen's desktop, as the desk's applet there sees them (com.viviatech.desk KdeWidgets.qml), while somebody
    // looks (`looking`): screen -> [{ id, plugin, name, icon, applet, x, y, w, h, rim: how much of that is its frame }], px from the screen's corner
    property var beside: ({})
    function setBeside(scr, list) {
        const of = l => JSON.stringify((l || []).map(w => [w.id, w.name, w.x, w.y, w.w, w.h]))
        if (of(beside[scr]) !== of(list)) beside = Object.assign({}, beside, { [scr]: list })
    }
    // where the system's glyphs are on a screen, whichever panel they open (SystemIsland)
    function statusIsland(scr) { return island("control", scr) ?? island("quick", scr) }

    // Panels a bar button of their own opens on a screen (com.viviatech.button), as "kind@screen" -> how many buttons:
    // the status island then leaves out its own way there (the room's bulb), so there's one, and one island to grow from.
    property var takers: ({})
    function take(k, scr, on) {
        const key = k + "@" + scr, n = Math.max(0, (takers[key] || 0) + (on ? 1 : -1))
        const next = Object.assign({}, takers)
        if (n) next[key] = n
        else delete next[key]
        takers = next
    }
    function taken(k, scr) { return (takers[k + "@" + scr] || 0) > 0 }

    // What a screen has once where several widgets could bring it (its app drawer, with app icons on two taskbars): each stands for it by its
    // widget's number, and the oldest has it.
    property var standing: ({})                 // "kind@screen" -> [their numbers]
    function stand(k, scr, id, on) {
        const key = k + "@" + scr, left = (standing[key] || []).filter(x => x !== id)
        standing = Object.assign({}, standing, { [key]: on ? left.concat([id]) : left })
    }
    function first(k, scr) { const l = standing[k + "@" + scr] || []; return l.length ? Math.min(...l) : -1 }

    // Open a screen's app drawer for a moment (Glimpse, island "strip"): asked by something that isn't the pointer.
    signal stripAsked(string screenName)

    // an item's rect in global logical px (x, y: a point of the item's own; width, height: passed through).
    // Not mapToGlobal: that adds Qt's idea of the window's global position, which can go stale for a bar
    // (2026-11-16, a monitor coming back after a power cut moved the 1440p from x 0 to 2400 and its bar's items
    // still mapped as if at 0: what stands on an island's roof stood on the 4K). The item's place in its window plus the
    // window's offset in its own screen, clamped to that screen (a bar filling the width sits at 0).
    // (and a bar on a side starts under an app drawer along the screen's top edge, which has that room for itself: KWin
    // moves the bar down without a word to it)
    function pushedBy(win, scr) {
        const side = win && win.thickness !== undefined && (win.location === 5 || win.location === 6)       // (Plasma's LeftEdge, RightEdge)
        return side ? drawerRoom(Array.from(Qt.application.screens).find(s => s.name === scr)).top : 0
    }
    function rectOf(item, x, y, width, height) {
        const win = item.Window.window, s = win ? win.screen : null
        if (!s) { const g = item.mapToGlobal(x, y); return { x: g.x, y: g.y + pushedBy(win, item.Screen.name), width: width, height: height } }
        const p = item.mapToItem(null, x, y)
        const inside = (v, room) => Math.max(0, Math.min(v, Math.max(0, room)))
        return { x: s.virtualX + inside(win.x - s.virtualX, s.width - win.width) + p.x,
                 y: s.virtualY + inside(win.y - s.virtualY, s.height - win.height) + pushedBy(win, s.name) + p.y, width: width, height: height }
    }
}
