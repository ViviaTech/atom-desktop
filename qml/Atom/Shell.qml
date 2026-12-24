pragma Singleton
import QtQuick
import Atom.Native

// The rice shell's switchboard: which panel is open, on which screen, and the island it grew from.
// Bar widgets (islands) ask for panels; each screen's host (com.viviatech.shell) draws them on its sheet.
// plasmashell loads every widget in one QML engine and Atom is imported by URI (QML_IMPORT_PATH), so
// this is one object for all of them. Plain data only crosses here (strings, numbers, plain objects):
// widgets load Rice from their own paths, so their Rice types never match the host's.
//
//   Shell.toggle("calendar", Screen.name, island.globalRect())       Shell.kind, Shell.screen, Shell.anchor
QtObject {
    id: shell

    // what the sheet can show: kind -> the panel's QML (each takes ricePalette, screenName, ui, kind, args).
    // Any bar widget using Rice.PortalHost auto-registers its kind to portalUrl on demand; modules may also
    // register custom panel URLs dynamically via Shell.registerPanel(kind, url).
    readonly property url portalUrl: Qt.resolvedUrl("panels/Portal.qml")
    property var panels: ({
        calendar: Qt.resolvedUrl("panels/Calendar.qml"),
        control: Qt.resolvedUrl("panels/Control.qml"),
        quick: Qt.resolvedUrl("panels/Control.qml"),    // its light version (it goes by its kind)
        traymenu: Qt.resolvedUrl("panels/TrayMenu.qml"),
        clipboard: Qt.resolvedUrl("panels/Clipboard.qml"),
        room: Qt.resolvedUrl("panels/Room.qml"),
        gamekeeper: Qt.resolvedUrl("panels/GameKeeper.qml"),   // Game Keeper outside games (the game menu is GameMenu, its own surface)
        stats: portalUrl,
        apps: portalUrl,        // the status island's stack of quiet apps
        welcome: Qt.resolvedUrl("panels/Welcome.qml"),  // the first steps after an install (Welcome.qml says when)
        demo: Qt.resolvedUrl("panels/Demo.qml"),
        demo2: Qt.resolvedUrl("panels/Demo.qml"),
    })
    function registerPanel(k, url) {
        if (!k || !url || panels[k] === url) return
        const p = Object.assign({}, panels)
        p[k] = url
        panels = p
    }
    // a panel's name in words (its window's title: what a screen reader says as it opens). A widget's own panel has its
    // widget's (Rice/PortalHost.qml)
    property var names: ({
        launcher: "Launcher", power: "Power", gamemenu: "Game menu", bareditor: "Edit the taskbar", control: "Control Center", quick: "Control Center",
        calendar: "Calendar", clipboard: "Clipboard", room: "Room", gamekeeper: "Game Keeper", apps: "Notifications", welcome: "First steps", traymenu: "Menu", look: "The desktop's look"
    })
    function nameOf(k) { return names[k] || "" }
    function setName(k, name) {
        if (!name || names[k]) return
        const n = Object.assign({}, names)
        n[k] = name
        names = n
    }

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
    property double lastAgendaAt: 0         // throttle clock agenda.py refreshes across screens
    property bool debug: false              // tests: log every transition (console.warn "ATOM")
    property bool standInRadios: false      // tests: NetworkManager and BlueZ are the test's own (tools/nested/radios.py): they really run
    property bool quitting: false
    property Connections appWatch: Connections { target: Qt.application; function onAboutToQuit() { shell.quitting = true } }
    property string styleOverride: ""       // tests: the nested session's launcher style (its config's atom-test-style)
    signal refocus()                        // launcher applet popup collapsed after Meta: re-claim Stage's keyboard focus

    // The bar's islands live on ONE screen at a time; KWin's rice_islands script picks it and fades the bars
    // (kwin/rice_islands), and says so over D-Bus (Atom.Native Bus, topic "bar"): `screen` holds the islands
    // ("" = none, every screen fullscreen), `covered` lists the screens a fullscreen window covers, `pointer`
    // is the pointer's screen, `every` says that each screen's islands show (Prefs.barFollow off): `screen` is then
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
            else if (topic === "look" && data && data.op === "edit") shell.tryOn(data.tab, data.screen)
        }
    }
    function takeBar(v) {
        const next = v ?? null
        if (JSON.stringify(next) !== JSON.stringify(barState)) barState = next
    }
    Component.onCompleted: { takeBar(Bus.get("bar")); updateCover() }
    function barShown(screenName) {
        if (!bar || bar.screen === screenName) return true
        return !!bar.every && [].concat(bar.covered || [], bar.cover || []).indexOf(screenName) < 0
    }
    // the launcher (not the search-only finder) or the power page has this screen: what's under them (the bar's
    // docked look, its floor) holds still, else it flips as the launcher minimizes the screen's windows
    function holdsScreen(screenName) {
        return kind === "power"
            || (screen === screenName && ((kind === "launcher" && !(args && args.searchOnly))
                                          || (!!under && under.kind === "launcher")))
    }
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
        const parts = key.split("/")
        console.warn("ATOM island", parts[1], "at", Math.round(r.x + r.width / 2), Math.round(r.y + r.height / 2), "on", parts[0])
    }
    onDebugChanged: if (debug) for (const key in islands) logIsland(key, islands[key])
    // The screens the shell's own full-screen surfaces cover: the launcher's (not its search-only finder, which
    // leaves the screen be). KWin's rice_islands script reads it (Bus Peek "cover") as it does a fullscreen
    // window: the bar's islands get out of the way, to another screen, as they do for a game. And the one screen
    // whose bar must show wherever the pointer goes (`pin`): the taskbar editor's (its bar is its workbench) and the look deck's.
    // `every`: the islands on every screen (Prefs.barFollow off).
    function updateCover() {
        const home = kind === "launcher" ? { screen: screen, args: args } : under && under.kind === "launcher" ? under : null
        const on = home && home.screen && !(home.args && home.args.searchOnly)
        const next = { screens: on ? [home.screen] : [], pin: kind === "bareditor" || (kind === "look" && !under) ? screen : "", every: !Prefs.barFollow }
        const now = Bus.get("cover")
        if (JSON.stringify({ screens: now && now.screens ? now.screens : [], pin: now && now.pin ? now.pin : "", every: !!(now && now.every) }) !== JSON.stringify(next))
            Bus.set("cover", next)
    }
    property Connections prefsWatch: Connections { target: Prefs; function onBarFollowChanged() { shell.updateCover() } }
    onScreenChanged: updateCover()
    onArgsChanged: updateCover()
    onKindChanged: {
        updateCover()
        if (debug) console.warn("ATOM shell kind", JSON.stringify(kind), "screen", screen, Date.now() % 100000)
        // a game controller drives the full-screen ones as the keyboard does (Atom.Native Gamepad: read only
        // while one of them is open, never while a game is)
        Gamepad.active = kind === "launcher" || kind === "power" || kind === "bareditor" || kind === "look"
        if (kind !== "look") behind = null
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
    }
    property Connections screensWatch: Connections {
        target: Qt.application
        function onScreensChanged() { shell.syncScreens() }
    }
    property Instantiator surfaces: Instantiator {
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
    function open(k, scr, anchorRect, a) {
        hoverWait.stop()
        // kind last: it's the one hosts react to, the rest is read then. The screen just before it: a
        // panel moving to another screen (the launcher follows the pointer) keeps its kind, so the new
        // screen's host reacts to the screen and must find the anchor and args already there
        if (k === "power" && kind === "launcher" && (scr || "") === screen && !(args && args.searchOnly))
            under = { kind: kind, screen: screen, args: args }      // (first: the launcher never sees itself go)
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
        const u = under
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
    // The look deck (look/LookDeck.qml: how the desktop looks, tried on the desktop itself), on its tab `tab`; `more`: { ask: the
    // question it's on, all: for every screen }
    function tryOn(tab, scr, more) { open("look", scr || home(""), null, Object.assign({ tab: tab || "whole" }, more || {})) }
    // ...and what it has up behind it, dressed in what's being tried on: a panel or "keyboard" ({ kind, screen, floor: how far
    // down the screen it may reach }), which take no keys there; the launcher is `under` it, as under the power page
    property var behind: null
    property real deckTop: 0                // (where the deck stands on its screen: messages stay above it)
    function showBehind(k, floor) {
        if (kind !== "look") return
        under = k === "launcher" ? { kind: k, screen: screen, args: ({}) } : null
        behind = k && k !== "launcher" ? { kind: k, screen: screen, floor: floor } : null
        updateCover()
    }
    function toggle(k, scr, anchorRect, a) {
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
        if (!kind || (kind in solo) || (k in solo) || kind === k || screen !== scr) { hoverWait.stop(); return }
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
            if (n && shell.kind && !(shell.kind in shell.solo) && shell.kind !== n.k && shell.screen === n.scr) {
                shell.open(n.k, n.scr, n.anchor, n.args)
                shell.followedAt = Date.now()
            }
        }
    }
    // kinds that never follow the pointer (and never open by it): their own surfaces, not the sheet; and the first steps,
    // in the middle of the screen
    readonly property var solo: ({ launcher: true, power: true, gamemenu: true, bareditor: true, look: true, welcome: true })

    // portals: a bar widget whose popup content is its own (its data lives there) registers it here, per
    // screen, while it's shown there (Rice/PortalHost.qml does both); panels/Portal.qml makes it on the sheet, in the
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
        if (!(k in panels)) registerPanel(k, portalUrl)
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
    // A bar laid its islands out again (or was pushed down by the strip): each says where it is now, once that has settled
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
    function underSheet(r, scr) {
        const s = sheets[scr]
        return !!s && !!r && s.x < r.x + r.width && r.x < s.x + s.width && s.y < r.y + r.height && r.y < s.y + s.height
    }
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

    // Show a screen's top strip for a moment (Glimpse, island "strip"): asked by something that isn't the pointer.
    signal stripAsked(string screenName)

    // an item's rect in global logical px (x, y: a point of the item's own; width, height: passed through).
    // Not mapToGlobal: that adds Qt's idea of the window's global position, which can go stale for a bar
    // (2026-11-16, a monitor coming back after a power cut moved the 1440p from x 0 to 2400 and its bar's items
    // still mapped as if at 0: what stands on an island's roof stood on the 4K). The item's place in its window plus the
    // window's offset in its own screen, clamped to that screen (a bar filling the width sits at 0).
    // (and a bar at the top or on a side starts under the strip along the screen's top edge, which has that room for
    // itself: KWin moves the bar down without a word to it)
    function pushedBy(win, scr) {
        const strip = win && win.thickness !== undefined && win.location !== undefined && win.location !== 4 ? island("strip", scr) : null      // (4: Plasma's BottomEdge)
        return strip ? strip.height : 0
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
