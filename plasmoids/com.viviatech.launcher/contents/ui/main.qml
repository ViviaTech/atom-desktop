import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import QtCore
import QtQuick.Controls as QQC2
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.kicker as Kicker
import org.kde.plasma.plasma5support as P5Support
import Atom
import Atom.Native
import Rice

// The launcher: the bar's jewel (the accent pill) and, when it's clicked or Meta is pressed, a fullscreen
// home screen that opens out of it (Stage.qml, "Atom Home"): pages of rows (your pins and recents, games
// with Steam's art, apps by category) under a hero for the focused item, or the Theme page. Typing
// searches apps, settings, files and maths (KRunner), grouped by kind. Favourites are Plasma's shared
// ones (Kickoff's). Its own data (Steam's art, when apps were used): rice.py launcher-data.
// Meta opens it on the screen of the active window (X-Plasma-Provides: org.kde.plasma.launchermenu);
// Meta+Shift+W opens it on the wallpapers; the wheel over the jewel steps this screen's wallpaper.
// Open/closed lives in Atom.Shell (kind "launcher"), so every bar's launcher agrees on it.
PlasmoidItem {
    id: root

    RicePalette { id: pal; output: Screen.name }
    Account { id: me }
    // the stage is one design size on every screen, scaled like the bar (rice settings bar_scale) and a
    // little larger than the bar's widgets: it has the whole screen
    readonly property real s: pal.uiScale
    readonly property real k: 1.15
    function px(n) { return Math.round(n * s * k) }

    // ------------------------------------------------------------------ open / close (Atom.Shell)
    readonly property var screens: Array.prototype.slice.call(Qt.application.screens)
    // until the item sits in its panel window, Screen.name reports the primary screen
    readonly property var myScreen: root.Window.window ? (screens.find(sc => sc.name === Screen.name) ?? null) : null
    readonly property string myScreenName: myScreen ? myScreen.name : ""
    // (also under the power page opened from it: still open, beneath)
    readonly property bool shown: Shell.screen === myScreenName && (Shell.kind === "launcher" || (!!Shell.under && Shell.under.kind === "launcher"))
    // the bar is docked (a window touches it or is maximized on its screen: its islands flatten, square): the
    // Atom Bar says so, or on KDE's panel Plasma's own panel item (Panel.qml touchingWindow)
    BarContext { id: barCtx; widget: root }
    readonly property real barScale: root.s * barCtx.grow       // (the emblem's: the stage is the whole screen's)
    readonly property bool docked: barCtx.docked
    // the bar this jewel sits on (global logical px; Plasma places its panel windows itself, so Qt knows
    // where they are): the stage covers it with the wallpaper while open
    readonly property var panelWindow: root.Window.window
    readonly property rect panelRect: panelWindow ? Qt.rect(panelWindow.x, panelWindow.y, panelWindow.width, panelWindow.height)
                                                  : Qt.rect(0, 0, 0, 0)
    // all: something was launched, so whatever the launcher was opened over (Game Keeper's game menu) goes too
    function close(all) { if (Shell.kind === "launcher") Shell.close("launcher", all === true) }
    // opening clears the desk: the windows fly into their pins and come back on close (Atom Windows)
    // (in every blur style, and under the power page too: the user, 2026-11-15)
    // (but in the Customize page's picture, which shows them too)
    readonly property bool clearDesk: Shell.kind !== "customize"
    // the power overlay (the shell's): every screen blurs, the session's actions big on this one
    function openPower(from) { Shell.open("power", Shell.screen || myScreenName, from || null) }
    // Meta (this applet holds the launcher shortcut): open on the screen of the active window, or close.
    // Plasma also expands the applet on activation (activationTogglesExpanded: false would make that
    // "always expand"): its popup is never wanted, so it folds straight back, before it can map (a
    // change made inside this handler is ignored: the next turn of the event loop)
    onExpandedChanged: {
        if (Shell.debug) console.warn("ATOM launcher expanded", root.expanded, Date.now() % 100000)
        if (root.expanded) Qt.callLater(() => { root.expanded = false })
        else if (Shell.kind === "launcher") Shell.refocus()
    }
    Connections {
        target: Plasmoid
        function onActivated() {
            if (Shell.kind === "launcher") { Shell.close("launcher"); return }
            // where the islands are (kwin/rice_islands: the pointer's screen unless fullscreen covers it)
            const scr = Shell.home(root.myScreenName)
            Shell.open("launcher", scr, Shell.island("launcher", scr), { input: "keys" })
        }
    }

    // ------------------------------------------------------------------ KRunner, replaced
    // Atom.Native's KRunner holds KRunner's place on the bus: its shortcut (Alt+Space, Alt+F2, Search; Alt+Shift+F2
    // with the clipboard) and typing on the desktop open the finder, the launcher's search alone (Stage's
    // search-only mode: no backdrop, no home, the windows stay). Every bar has a launcher: the one on the islands'
    // screen answers.
    Component.onCompleted: {
        KRunner.active = true
        root.style = root.styleWanted
        if (!Shell.quitting && !Shell.launcherHost) Shell.launcherHost = root
    }
    Component.onDestruction: {
        hostElect.stop()
        if (Shell.launcherHost === root) Shell.launcherHost = null
    }
    Timer {
        id: hostElect
        interval: 80
        onTriggered: if (!Shell.quitting && !Shell.launcherHost) Shell.launcherHost = root
    }
    Connections {
        target: Shell
        function onLauncherHostChanged() { if (!Shell.quitting && !Shell.launcherHost) hostElect.restart() }
    }
    readonly property bool isHost: Shell.launcherHost === root
    readonly property var host: Shell.launcherHost || root
    Connections {
        target: KRunner
        function onRequested(action, query) {
            const scr = Shell.home((Shell.bar && Shell.bar.pointer) || (root.screens[0] ? root.screens[0].name : ""))
            if (scr === root.myScreenName) root.find(action, query)
        }
    }
    function find(action, query) {
        if (Shell.debug) console.warn("ATOM find", action, JSON.stringify(query), "open", Shell.kind, Date.now() % 100000)
        if (action === "toggle" && Shell.kind === "launcher") { Shell.close("launcher"); return }
        if (action === "clipboard") {
            root.find("query", String(Notify.clipboard.currentText || "").split("\n")[0].trim())
            return
        }
        const st = stages.objectAt(0)?.item
        // (typing on the desktop: a word it sent on its way here while the rest was already typed in the search)
        if (action === "query" && query && Shell.kind === "launcher" && root.query.startsWith(query)) return
        if (Shell.kind === "launcher" && Shell.screen === myScreenName && st) { st.openSearch(query || ""); return }
        Shell.open("launcher", myScreenName, null, { searchOnly: true, query: query || "" })
    }

    RiceShell {
        id: sh
        onNewData: (source, data) => disconnectSource(source)
    }
    function run(cmd) { sh.connectSource(cmd + " #run") }      // a fixed set of commands: fixed names (RiceShell)

    // Atom Home's Theme page (the stage watches themeAsk) and Atom Manager (watches managerAsk)
    // door: the page the launcher was opened on from outside it ("theme" by Meta+Shift+W or from Atom Settings, "manager"):
    // leaving that page closes the launcher, whose Home was never asked for. The stage empties it on the way to another page
    property string door: ""
    property int themeAsk: 0
    property string themeRow: ""
    function openTheme(row) { themeRow = row || ""; themeAsk++ }
    property int managerAsk: 0
    property string managerSec: ""
    function openManager(sec) { managerSec = sec || ""; managerAsk++ }
    // Meta+Shift+W (bin/wallpapers.sh) and Atom Settings doors post "themeOpen" / "managerOpen" on
    // Atom.Native Bus before opening the launcher: read and clear in-process (zero shell fork on normal opens)
    onShownChanged: {
        if (root.shown && !root.stageReady) root.stageReady = true
        if (root.shown && Shell.debug) console.warn("ATOM launcher categories", JSON.stringify(root.categories.map(c => c.id + " " + c.icon + " " + c.label)))
        root.door = ""
        Qt.callLater(root.takeStyle)        // a launcher style chosen while it was open applies once it's closed
        if (root.shown) {
            const note = Bus.get("themeOpen")
            if (note && note.tab) {
                Bus.set("themeOpen", null)
                const age = note.at ? Date.now() / 1000 - Number(note.at) : 0
                if (age <= 5 && ["walls", "colours", "materials", "taskbar", "looks", "launcher", "desktop", "desk", "lock", "lights", "modules"].indexOf(note.tab) >= 0) {
                    const tab = note.tab
                    Qt.callLater(() => { root.openTheme(tab); root.door = "theme" })
                }
            }
            const mnote = Bus.get("managerOpen")
            if (!note && !mnote && !(Shell.args && Shell.args.searchOnly)) Welcome.did("launcher")
            if (mnote) {
                Bus.set("managerOpen", null)
                const mage = mnote.at ? Date.now() / 1000 - Number(mnote.at) : 0
                const sec = String(mnote.sec || mnote.section || "updates")
                if (mage <= 5 && ["updates", "health", "credits", "system"].indexOf(sec) >= 0) {
                    Qt.callLater(() => { root.openManager(sec); root.door = "manager" })
                }
            }
        }
    }
    // the launcher's own size (settings launcher.size, the Theme page's "Launcher size"), read live
    readonly property real homeSize: Prefs.get("launcher.size")

    // the hero image: chosen here, or this screen's wallpaper
    readonly property var cfg: Plasmoid.configuration

    toolTipMainText: "Apps"
    toolTipSubText: "Search apps, settings, files and maths · Meta"
    preferredRepresentation: compactRepresentation

    // ------------------------------------------------------------------ models (shared across bars via Shell.launcherHost)
    // Only the host bar's launcher applet builds Kicker's RootModel, HomeModel, and (lazily on first
    // search) RunnerModel; other bars' launcher applets reuse them instead of loading 3x catalogs and
    // 27 KRunner plugins at login.
    Instantiator {
        id: rootModelInst
        active: root.isHost
        model: 1
        onObjectAdded: (index, object) => root.collectCategories(object)
        delegate: Kicker.RootModel {
            id: rm
            autoPopulate: false
            appletInterface: root
            flat: true
            sorted: true
            showSeparators: false
            showAllApps: true
            showAllAppsCategorized: false
            showTopLevelItems: false
            showRecentApps: true
            showRecentDocs: false
            showPowerSession: false
            highlightNewlyInstalledApps: false
            onRefreshed: root.collectCategories(rm)
            onCountChanged: root.collectCategories(rm)
            Component.onCompleted: {
                favoritesModel.initForClient("com.viviatech.launcher")
                refresh()
            }
        }
    }
    readonly property var ownRootModel: rootModelInst.object
    readonly property var ownFavorites: ownRootModel ? ownRootModel.favoritesModel : null
    readonly property var favorites: host.ownFavorites

    // All, Recent, then the menu's categories: { id, label, icon, model }. The menu's labels are in the user's language, so
    // which category one is comes from its icon's name (applications-games: "games")
    readonly property var catGlyphs: ({
        development: "code", education: "school", games: "sports_esports", graphics: "palette", internet: "language", network: "language",
        multimedia: "play_circle", office: "description", science: "science", engineering: "science", toys: "toys", utilities: "construction",
        accessories: "construction", system: "settings", settings: "tune", help: "help", other: "inventory_2"
    })
    function catId(iconName) {
        const n = String(iconName || "").replace(/-symbolic$/, "")
        if (/^help-/.test(n)) return "help"
        if (/^preferences-/.test(n)) return "settings"
        return n.replace(/^applications-/, "")
    }
    property var ownCategories: []
    readonly property var categories: host.ownCategories
    property int category: 0
    function collectCategories(src) {
        const R = src || ownRootModel
        if (!R) return
        const out = []
        let all = null, recent = null
        for (let i = 0; i < R.count; i++) {
            const m = R.modelForRow(i)
            const label = String(R.data(R.index(i, 0), Qt.DisplayRole) || "")
            if (!m || !label) continue                      // separator
            if (m.description === "KICKER_ALL_MODEL") all = { id: "all", label: "All apps", icon: "apps", model: m }
            else if (i === 0) recent = { id: "recent", label: "Recent", icon: "history", model: m }
            else {
                const what = catId(R.data(R.index(i, 0), Qt.DecorationRole))
                // (a menu of the user's own can give two categories one icon: each keeps an id of its own)
                out.push({ id: out.some(c => c.id === what) ? what + "-" + i : what, label: label, icon: catGlyphs[what] || "folder", model: m })
            }
        }
        ownCategories = [all, recent].filter(c => c && c.model.count > 0).concat(out)
        if (category >= ownCategories.length) category = 0
    }
    readonly property var browseModel: categories.length ? categories[category].model : null

    // One shared HomeModel for every screen's Stage (pages, Steam art, usage, and AppsPage's byCat)
    Instantiator {
        id: homeModelInst
        active: root.isHost && !!root.ownRootModel
        model: 1
        delegate: HomeModel { launcher: root }
    }
    readonly property var ownHomeModel: homeModelInst.object
    readonly property var homeModel: host.ownHomeModel

    // Lazy KRunner: zero runner plugins load at login; instantiated once on the host upon first search
    // (the runner's groups come in this order, one per runner: SearchList goes by it)
    readonly property var runnerIds: ["krunner_services", "krunner_systemsettings", "calculator", "unitconverter",
                                      "krunner_sessions", "krunner_powerdevil", "locations", "baloosearch", "krunner_webshortcuts"]
    property bool runnerWanted: false
    property string hostQuery: ""
    function ensureRunner() {
        if (isHost) runnerWanted = true
        else if (host && host !== root) host.ensureRunner()
    }
    Timer {
        id: runnerWarm
        interval: 4500
        running: root.isHost && !root.runnerWanted && !Shell.quitting
        onTriggered: root.ensureRunner()
    }
    Instantiator {
        id: runnerInst
        active: root.isHost && root.runnerWanted
        model: 1
        delegate: Kicker.RunnerModel {
            appletInterface: root
            favoritesModel: root.ownFavorites
            mergeResults: false
            query: root.hostQuery
            runners: root.runnerIds
        }
    }
    Kicker.DragHelper { id: dragHelper; dragIconSize: Kirigami.Units.iconSizes.medium }
    // for the stage (Stage.qml)
    readonly property var ownRunner: runnerInst.object
    readonly property var runnerModel: host.ownRunner
    readonly property var kickerDrag: dragHelper
    readonly property var menu: ctx

    property string query: ""
    onQueryChanged: {
        if (Shell.debug) console.warn("ATOM search asks", JSON.stringify(query), Date.now() % 100000)
        if (query !== "") ensureRunner()
        if (host) host.hostQuery = query
        selIndex = 0; selMoved = false; openNext = false
        awaiting = query !== ""; awaitCap.restart()
    }
    // KRunner is still working on this query. The model debounces before it starts, so a query
    // counts as pending from the moment it's typed until KRunner says it's done (capped, in case
    // that never comes): no "nothing found" flash while results are on their way
    property bool awaiting: false
    Timer { id: awaitCap; interval: 4000; onTriggered: root.awaiting = false }
    readonly property bool searching: query !== "" && (awaiting || !!(runnerModel && runnerModel.querying))

    // what the search found, one list for every style (SearchList.qml), and the entry selected in it (a style may keep its own)
    SearchList { id: searchList; launcher: root; active: root.shown }
    readonly property var found: searchList.results
    property int selIndex: 0
    property bool selMoved: false           // by the user: it stays on its entry while more comes in
    property string selKey: ""
    property bool openNext: false           // Enter came before anything was found: the first match opens as it arrives
    onFoundChanged: {
        const i = selMoved ? found.findIndex(f => f.key === selKey) : 0
        selIndex = Math.max(0, i)
        if (i < 0) selMoved = false
        if (openNext && found.length) { openNext = false; Qt.callLater(activateSelection) }
    }
    function selectFound(i) {
        if (i < 0 || i >= found.length) return
        selIndex = i; selKey = found[i].key; selMoved = true
    }
    function moveSelection(d) { selectFound(selIndex + d) }
    function activateSelection() { if (found.length) openFound(found[selIndex]); else openNext = query.trim() !== "" }
    Connections {
        target: root.runnerModel
        enabled: !!root.runnerModel
        function onQueryFinished() { root.awaiting = false }
    }

    // open one of them
    function openFound(it) {
        if (!it) return
        if (Shell.debug) console.warn("ATOM found open", it.key)
        if (it.place) openPlace(it.place)
        else if (it.model) launch(it.model, it.row)
        else if (it.web) {
            Qt.openUrlExternally("https://duckduckgo.com/?q=" + encodeURIComponent(query.trim()))
            close(true)
        }
    }
    // one of Atom's own places: a panel on this screen, the power page, or a page of this launcher
    function openPlace(id) {
        const scr = Shell.screen || myScreenName, st = stages.objectAt(0)?.item
        if (id === "power") { openPower(null); return }
        if (id === "welcome") { Welcome.show(scr); return }
        if (id === "bareditor") { Bus.send("atombar", { bar: "here", op: "edit" }); return }
        if (id.startsWith("look:")) { const tab = id.slice(5); Shell.tryOn(tab === "material" ? "taskbar" : tab, scr, tab === "material" ? { ask: tab } : null); return }
        if (id === "theme" || id === "manager") {
            if (st && !(Shell.args && Shell.args.searchOnly)) {
                st.closeSearch()
                if (id === "theme") openTheme("walls"); else openManager("updates")
            } else {            // from the search alone: it goes, then the launcher opens on that page
                Bus.set(id === "theme" ? "themeOpen" : "managerOpen", { tab: "walls", sec: "updates", at: Date.now() / 1000 })
                reopen.screen = scr
                close(true)
                reopen.restart()
            }
            return
        }
        Shell.open(id, scr, Shell.island(id, scr) ?? Shell.statusIsland(scr))
    }
    Timer {
        id: reopen
        property string screen: ""
        interval: 60
        repeat: true
        onTriggered: {
            const st = stages.objectAt(0)?.item
            if (st && st.phase && st.phase !== "closed") return
            stop()
            if (!Shell.busy) Shell.open("launcher", screen, Shell.island("launcher", screen), { input: "keys" })
        }
    }

    function launch(model, row) {
        model.trigger(row, "", null)
        root.close(true)
    }
    function isFavorite(id) { return !!id && !!favorites && favorites.isFavorite(id) }
    function toggleFavorite(id) {
        if (!id || !favorites) return
        if (favorites.isFavorite(id)) favorites.removeFavorite(id)
        else favorites.addFavorite(id)
    }

    function greeting(h) { return h < 5 ? "Up late," : h < 12 ? "Good morning," : h < 18 ? "Good afternoon," : "Good evening," }

    // battery saver (plasma-rice/bin/battery-saver.py): its switch on the top bar shows only while the laptop
    // runs on battery (the charger unplugged), or while the saver is still on. Plasma's power engine follows
    // UPower's signals, so nothing is polled. The script refuses to start on the charger, and displayd ends the
    // saver when the charger comes back: nothing here has to.
    P5Support.DataSource {
        engine: "powermanagement"
        connectedSources: ["Battery", "AC Adapter"]
        onNewData: (source, data) => { if (source === "AC Adapter") root.ac = data; else root.batt = data }
    }
    property var batt: ({})
    property var ac: ({})
    readonly property bool unplugged: batt["Has Battery"] === true && ac["Plugged in"] === false
    WatchedJson {
        id: saverFile
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.local/state/rice/battery-saver.json"
        onChanged: root.saverBusy = false
    }
    readonly property bool saverOn: !!(saverFile.value && saverFile.value.on)
    property bool saverBusy: false          // a switch sent, until the file changes
    property bool saverWant: false
    readonly property bool saverShown: saverBusy ? saverWant : saverOn
    function setSaver(on) {
        if (on && !unplugged) return        // (on battery only; the script refuses too)
        saverWant = on; saverBusy = true; saverTimeout.restart()
        run('python3 "$HOME/.config/plasma-rice/bin/battery-saver.py" ' + (on ? "on" : "off"))
    }
    Timer { id: saverTimeout; interval: 8000; onTriggered: root.saverBusy = false }    // it was already so (or refused)

    // ------------------------------------------------------------------ right-click menu
    PlasmaExtras.Menu {
        id: ctx
        property var target: null          // { model, row, favoriteId }
        // KDE's names for what Atom's bar does, by the actions' ids (a Plasma that renames them shows its own text)
        readonly property var names: ({ addToTaskManager: "Pin to the taskbar", addToPanel: "Put on the taskbar as a widget", addToDesktop: "Put on the desktop" })
        // item: the delegate, whose `model` has Kicker's roles by name (favoriteId, actionList): no role
        // numbers, which are Kicker's private enum and can move in a Plasma release
        function openFor(item, model, row) {
            clearMenuItems()
            const roles = item.roles ?? item.model ?? {}      // a HomeTile carries them as roles
            const fav = roles.favoriteId
            target = { model: model, row: row, favoriteId: fav }
            visualParent = item
            if (fav) addMenuItem(menuItem.createObject(ctx, {
                text: root.isFavorite(fav) ? "Unpin from launcher" : "Pin to launcher",
                icon: root.isFavorite(fav) ? "window-unpin" : "window-pin", act: { fav: true } }))
            const acts = roles.actionList || []
            let shown = fav ? 1 : 0, gap = shown > 0       // a line after "Pin", and between action groups
            for (const a of acts) {
                if (a.type === "separator" || a.type === "title") { gap = shown > 0; continue }
                if (/favorite/i.test(a.actionId || "")) continue
                if (gap) addMenuItem(menuItem.createObject(ctx, { separator: true }))
                gap = false
                shown++
                addMenuItem(menuItem.createObject(ctx, { text: ctx.names[a.actionId] ?? a.text, icon: a.icon || "", enabled: !a.disabled, act: a }))
            }
            open(0, item.height + Math.round(10 * root.s))      // under it (the tile it belongs to stays in sight)
        }
    }
    Component {
        id: menuItem
        PlasmaExtras.MenuItem {
            property var act: null
            onClicked: {
                const t = ctx.target
                if (!t || !act) return
                if (act.fav) { root.toggleFavorite(t.favoriteId); return }
                t.model.trigger(t.row, act.actionId, act.actionArgument)
                root.close(true)
            }
        }
    }

    // ------------------------------------------------------------------ panel: the emblem
    compactRepresentation: Island {
        id: compact
        kind: "launcher"
        args: ({ input: "pointer" })        // (opened by a click: in the pointer's look, no key hints)
        // a pill, not a square: the bar's one wide, accent-filled island (the bar's islands style: qml/AtomBar/styles/islands)
        Layout.minimumWidth: barCtx.upright ? 0 : Math.round(emblem.implicitWidth * 1.8 * root.barScale)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: barCtx.upright ? Math.round(emblem.implicitHeight * 1.5 * root.barScale) : 0
        Layout.preferredHeight: Layout.minimumHeight
        Layout.fillHeight: !barCtx.upright
        Layout.fillWidth: barCtx.upright
        Emblem {
            id: emblem
            anchors.centerIn: parent
            hovered: compact.containsMouse
            pressed: compact.pressed
            open: root.shown
            scale: root.barScale * 1.12       // vector, stays crisp
            // light on the accent fill: a white core and orbits with a breath of the tertiary,
            // candy satellites
            c1: "#ffffff"
            c2: C.mix(pal.tertiary, "#ffffff", 0.55)
            c3: C.mix(pal.red, "#ffffff", 0.15)
            c4: C.mix(pal.teal, "#ffffff", 0.15)
            glow: "#ffffff"
        }
        // under the pointer it speaks the launcher's focus language: the white ring its tiles wear (the
        // island's own glow brightens with it). It traces the island as the bar's style draws it (BarContext): a
        // corner notch has only its desktop sides, round only between them; a bubble goes all the way round; docked it
        // squares off with the bar. The island's glass is this item's rect.
        Item {
            id: ring
            anchors.fill: parent
            anchors.margins: barCtx.inset
            clip: true
            readonly property real sw: Math.max(2, Math.round(2.5 * root.barScale))
            readonly property bool vertical: barCtx.upright
            readonly property bool far: !barCtx.bar || barCtx.bar.edgeAtEnd         // (the screen's edge is below / to the right)
            // on past the edges the island is flush with, where the clip hides it
            readonly property real past: barCtx.notch ? ringEdge.radius + ring.sw + 1 : 0
            readonly property real start: barCtx.notch && (barCtx.cornerStart || !barCtx.atom) ? ring.past : 0
            readonly property real end: barCtx.notch && barCtx.cornerEnd ? ring.past : 0
            Rectangle {
                id: ringEdge
                x: ring.vertical ? (ring.far ? 0 : -ring.past) : -ring.start
                y: ring.vertical ? -ring.start : (ring.far ? 0 : -ring.past)
                width: ring.width + (ring.vertical ? ring.past : ring.start + ring.end)
                height: ring.height + (ring.vertical ? ring.start + ring.end : ring.past)
                radius: barCtx.radius >= 0 ? barCtx.radius : root.docked ? 0 : Tokens.radius.md
                color: "transparent"
                border.width: ring.sw
                border.color: C.alpha(pal.light ? pal.fg : "#ffffff", 0.95)
            }
            opacity: compact.containsMouse && !root.shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: Tokens.ms(compact.containsMouse ? 240 : 380); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
        }
    }

    // never shown (activation and clicks open the stage), but a panel applet draws nothing without one
    fullRepresentation: Item {}
    signal stageEntered()               // the stage's content starts coming in (the grid's apps follow)

    // ------------------------------------------------------------------ the stage (fullscreen, its own surface)
    // One per screen, in the chosen style (settings launcher.style: "simplified" = Stage.qml, or any folder
    // styles/NAME/ with a Stage.qml). Only that style's files are compiled and made: other styles cost nothing.
    // A new choice applies while the launcher is closed (never under an open one); a style that fails to load
    // falls back to simplified.
    readonly property string styleWanted: Shell.styleOverride || Prefs.get("launcher.style")      // (the override: nested tests only)
    property string style: ""               // what the stages show: set at start, then only by takeStyle (never a binding:
                                            // a binding swapped the launcher the moment the setting changed, open or not)
    // the swap waits for the stage to have closed (its closing animation plays out)
    function takeStyle() {
        if (root.shown || root.style === root.styleWanted) return
        const st = stages.objectAt(0) ? stages.objectAt(0).item : null
        if (st && st.phase && st.phase !== "closed") { styleWait.restart(); return }
        root.style = root.styleWanted
        for (let i = 0; i < stages.count; i++) {
            const l = stages.objectAt(i)
            if (l && String(l.source) !== String(root.styleUrl(root.style)))
                l.setSource(root.styleUrl(root.style), { screenObj: l.modelData, launcher: root, rice: pal, account: me })
        }
        if (root.restyling && root.restyling.style === root.style) {      // asked from the Theme page: open the new one there
            const r = root.restyling
            root.restyling = null
            restyleTimeout.stop()
            Qt.callLater(() => { Shell.open("launcher", r.screen, Shell.island("launcher", r.screen)); Windows.restore(r.screen, "restyle") })
        }
    }
    Timer { id: styleWait; interval: 80; onTriggered: root.takeStyle() }
    onStyleWantedChanged: takeStyle()
    // switching from the Theme page (its "Launcher style"; ThemeModel writes the setting): this launcher closes and the
    // other opens on the same screen once the setting has arrived; the windows stay away in between
    property var restyling: null            // { style, screen }
    function restyle(style) {
        const scr = Shell.screen || root.myScreenName
        root.restyling = { style: style, screen: scr }
        Windows.clear(scr, "restyle")
        restyleTimeout.restart()
        if (Shell.debug) Shell.styleOverride = style      // (the nested tests write no settings: the override stands in)
        root.close()
    }
    Timer {     // the setting never came (the command failed): the windows come back
        id: restyleTimeout; interval: 5000
        onTriggered: if (root.restyling) { Windows.restore(root.restyling.screen, "restyle"); root.restyling = null }
    }
    function styleUrl(name) { return Things.url(Things.get("launcher", name) || Things.get("launcher", "simplified")) }
    // Defer Stage creation until panels settle (~1.2 s + 250 ms stagger per screen, or immediately if
    // the launcher is opened first): avoids transient-screen tears at login (QQmlVMEMetaObject errors)
    // and keeps login off the critical path.
    property bool stageReady: false
    readonly property int screenIdx: myScreen ? Math.max(0, screens.indexOf(myScreen)) : 0
    Timer {
        id: stageDefer
        interval: 1200 + root.screenIdx * 250
        running: !root.stageReady && !!root.myScreen
        onTriggered: root.stageReady = true
    }
    Instantiator {
        id: stages
        model: root.stageReady && root.myScreen ? [root.myScreen] : []
        delegate: Loader {
            id: stageLoader
            required property var modelData
            // (no functions of its own: a delegate being dropped while the screen settles ran one in a dead context)
            Component.onCompleted: setSource(root.styleUrl(root.style || root.styleWanted), { screenObj: modelData, launcher: root, rice: pal, account: me })
            // (a new style: takeStyle reloads the live ones; a handler here ran in a dead delegate's context at start)
            onStatusChanged: if (status === Loader.Error && source !== root.styleUrl("simplified")) {
                console.warn("launcher: the style", root.style, "didn't load; simplified instead")
                setSource(root.styleUrl("simplified"), { screenObj: modelData, launcher: root, rice: pal, account: me })
            }
        }
    }
}
