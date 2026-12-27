import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import Atom
import Rice

// Atom Desk: what stands on the desktop of one screen. Which widgets there are, where they stand in the wallpaper, in what ink, and
// which figures sit on them is worked out by atom/desk (show.py), and read here from desktop-<screen>.json; each one is a window of
// its own on the layer-shell's bottom layer (WidgetWindow.qml), over the wallpaper and under every window. The widgets
// themselves are in widgets/, and in the add-ons somebody has (docs/ADDONS.md, "On the desktop"). The applet itself is an invisible speck
// on the desktop (the bar covers it).
//
// Cost: nothing moves while idle. The clock changes once a minute, the weather every 15, the music's progress every 2 s while
// it plays.
PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation
    fullRepresentation: Item {
        Layout.minimumWidth: 1
        Layout.minimumHeight: 1
        Layout.preferredWidth: 1
        Layout.preferredHeight: 1
    }

    RicePalette { id: rp; output: Screen.name }
    readonly property RicePalette pal: rp
    readonly property string screenName: Screen.name
    readonly property var qscreen: {
        // an applet out of its window (its screen is unplugged: TV focus) reports the primary screen in Screen.name,
        // and its clock piled up on the one screen left (when that screen isn't the primary)
        if (!root.Window.window) return null
        const all = Qt.application.screens
        for (let i = 0; i < all.length; i++) if (all[i].name === screenName) return all[i]
        return null
    }
    readonly property bool ready: pal.loaded && qscreen !== null && entries !== none

    // ---- what there is on this screen: { id: its entry }
    readonly property var none: ({})
    WatchedJson { id: file; atOnce: true; path: root.screenName ? sh.home + "/.local/state/rice/desktop-" + root.screenName + ".json" : "" }
    readonly property var said: file.value && file.value.format === 1 && Array.isArray(file.value.widgets) ? file.value : null
    readonly property var entries: {
        if (!said) return none
        const out = {}
        for (const e of said.widgets) if (e.box) out[e.id] = e
        return out
    }
    function linesOf(id) { return said ? said.widgets.filter(e => e.in === id) : [] }
    // what a widget is handed of the desktop (Atom DeskWidget)
    QtObject {
        id: handed
        readonly property RicePalette pal: rp
        readonly property date now: root.now
        readonly property var weather: root.weather
        readonly property var player: music
        readonly property string theme: root.said ? root.said.theme || "" : ""
        readonly property var screen: root.said ? { name: root.screenName, w: root.said.screen.w, h: root.said.screen.h, scale: root.said.screen.display.scale }
                                                : { name: root.screenName, w: 1, h: 1, scale: 1 }
    }
    readonly property var desk: handed

    // ---- time, to the minute
    property date now: new Date()
    Timer {
        id: tick
        interval: 60000 - (new Date().getSeconds() * 1000 + new Date().getMilliseconds()) + 50
        running: true
        repeat: true
        onTriggered: {
            root.now = new Date()
            interval = 60000 - (root.now.getSeconds() * 1000 + root.now.getMilliseconds()) + 50
        }
    }

    // ---- the weather (every desktop reads the file; one of them has it fetched, after login settles and every 15 minutes:
    // Shell.lastWeatherAt)
    WatchedJson { id: weatherFile; path: sh.home + "/.cache/rice/weather.json" }
    readonly property var weather: weatherFile.value
    RiceShell {
        id: sh
        onNewData: (source, data) => disconnectSource(source)
    }
    function refreshWeather() {
        const nowMs = Date.now()
        if (nowMs - Shell.lastWeatherAt < 60000) return
        Shell.lastWeatherAt = nowMs
        sh.connectSource('python3 "$HOME/.config/plasma-rice/bin/weather.py" >/dev/null #weather')
    }
    Timer { interval: 2500; running: true; onTriggered: root.refreshWeather() }
    Timer { interval: 15 * 60 * 1000; running: true; repeat: true; onTriggered: root.refreshWeather() }

    // ---- the desktop icons start beside the app drawer: Plasma only keeps them clear of its own panels, and
    // the drawer (a layer-shell window with an exclusive zone) clipped them. This applet shares the
    // containment's layout with the icon layer (the desktop's FolderViewLayerLoader), so it moves that layer
    // clear of it (Shell.drawerRoom) and leaves a small gap at the top. The opened band may still cover them.
    readonly property var iconInset: {
        const r = Shell.drawerRoom(Array.from(Qt.application.screens).find(s => s.name === Screen.name))
        return { left: r.left, top: r.top + Tokens.space.xs, right: r.right, bottom: r.bottom }
    }
    property Item iconLayer: null
    property int iconTries: 0
    function findIconLayer() {
        for (let p = root.parent; p; p = p.parent) {
            for (let i = 0; i < p.children.length; i++) {
                const c = p.children[i]
                if (c.view !== undefined && c.model !== undefined && c.ready !== undefined) return c
            }
        }
        return null
    }
    Timer {
        // the applet is put into the layout after it loads, so look until it's there; 10 s at most (a
        // desktop without icons, or a Plasma that renamed the loader, has nothing to move)
        interval: 500; running: root.iconLayer === null && root.iconTries < 20; repeat: true; triggeredOnStart: true
        onTriggered: {
            root.iconLayer = root.findIconLayer()
            if (root.iconLayer) for (const side of ["left", "top", "right", "bottom"]) root.iconLayer.anchors[side + "Margin"] = Qt.binding(() => root.iconInset[side])
            else if (++root.iconTries === 20) console.warn("atom desk: no desktop icon layer to move on", root.screenName)
        }
    }

    // ---- the wallpaper in this desktop's window: what KDE draws it with
    function wallpapers() {
        const w = root.Window.window, items = []
        const look = (it, deep) => {
            for (const c of it.children) if (/^WallpaperItem/.test(String(c))) items.push(c); else if (deep < 6) look(c, deep + 1)
        }
        if (w) look(w.contentItem, 0)
        return items
    }
    // one that moves plays over it
    readonly property string moves: said && said.moves || ""
    property Item wall: null
    property int wallTries: 0
    onMovesChanged: wallTries = 0
    Timer {
        interval: 500; running: root.moves !== "" && root.wall === null && root.wallTries < 40; repeat: true; triggeredOnStart: true
        onTriggered: { root.wall = root.wallpapers()[0] || null; root.wallTries++ }
    }
    Moving { parent: root.wall; anchors.fill: parent; z: 10; visible: root.wall !== null; screenName: root.screenName; video: root.wall ? root.moves : "" }

    // ---- the Customize page shows this desktop taken apart, the wallpaper a layer of its own (Shell.posed): meanwhile the desktop's
    // window, under the page, goes without it, and is icons and widgets alone
    readonly property bool posed: Shell.posed !== "" && Shell.posed === screenName
    property var bared: null                    // what it was: { items, window, color }
    onPosedChanged: posed ? bare() : dress()
    Component.onDestruction: dress()
    function bare() {
        const w = root.Window.window
        if (bared || !w) return
        const items = root.wallpapers()
        if (!items.length) { console.warn("atom desk: no wallpaper to put aside on", root.screenName); return }
        bared = { items: items.map(it => ({ it: it, opacity: it.opacity })), window: w, color: String(w.color) }
        for (const it of items) it.opacity = 0
        w.color = "transparent"
    }
    function dress() {
        if (!bared) return
        for (const x of bared.items) if (x.it) x.it.opacity = x.opacity
        if (bared.window) bared.window.color = bared.color
        bared = null
    }

    // ---- KDE's own widgets on this desktop, for the Customize page
    KdeWidgets { desk: root; screenName: root.screenName }

    // ---- what's playing, its position by 2 s
    NowPlaying { id: music; step: 2000 }

    // ---- the windows: one for each widget, made once this desktop's screen is known. One that comes on the list is added to them, one
    // that leaves it goes once it has faded: the others stay as they are
    ListModel { id: standing }         // [{ wid }]
    readonly property string ids: qscreen ? Object.keys(entries).join(" ") : ""
    onIdsChanged: {
        const there = []
        for (let i = 0; i < standing.count; i++) there.push(standing.get(i).wid)
        for (const id of ids ? ids.split(" ") : []) if (there.indexOf(id) < 0) standing.append({ wid: id })
    }
    function drop(id) {
        for (let i = 0; i < standing.count; i++)
            if (standing.get(i).wid === id && !entries[id]) return standing.remove(i)
    }
    Instantiator {
        model: root.qscreen ? standing : null
        delegate: WidgetWindow {
            d: root
            onGone: Qt.callLater(root.drop, wid)
        }
    }
}
