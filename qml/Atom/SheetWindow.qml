import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Atom.Native
import Rice

// One screen's shell surface: a transparent layer-shell window over the whole screen that is already mapped
// when it's asked for something (mapping one takes ~50 ms, switching its input mask ~1 ms), drawing the morphing
// sheet. Only the sheet takes the pointer (InputMask): clicks anywhere else reach the windows below, and the
// sheet, which takes the keyboard while open, closes when it loses it. KWin blurs what's behind the sheet's
// exact shape. It steps aside while a fullscreen window covers the screen, so games keep direct scan-out.
// It's mapped only where it can be needed, as a full-screen surface costs a render thread and its screen's
// buffers: near the pointer (Shell.near: it maps as the pointer arrives, before anything there can be clicked),
// or with a panel or cards on it; and a while after, so crossing back and forth maps
// nothing. Unmapped, it gives its graphics back (WindowRest).
Window {
    id: win
    required property var screenObj                 // the Qt screen it covers
    readonly property string screenName: screenObj ? screenObj.name : ""

    screen: screenObj
    x: screenObj ? screenObj.virtualX : 0           // keep Qt's idea of the position on this screen, or it
    y: screenObj ? screenObj.virtualY : 0           // re-homes the window to another one
    width: screenObj ? screenObj.width : 0
    height: screenObj ? screenObj.height : 0
    onScreenChanged: if (screenObj && screen?.name !== screenObj.name) screen = screenObj
    transientParent: null
    title: mine ? Shell.nameOf(Shell.kind) : ""
    color: "transparent"
    flags: Qt.FramelessWindowHint
    visible: !!screenObj && !Windows.isFullscreen(screenName) && !handingBack && kept
    readonly property bool needed: Shell.near(screenName) || up || sheet.phase !== "closed" || toasts.busy
    property bool kept: true
    onNeededChanged: {
        if (needed) { linger.stop(); kept = true }
        else linger.restart()
    }
    Component.onCompleted: if (!needed) linger.restart()
    Timer { id: linger; interval: 4000; onTriggered: win.kept = win.needed }
    WindowRest { window: win; resting: !win.kept }

    LayerShell.Window.scope: "atom-shell"
    LayerShell.Window.layer: behind && Shell.kind === "customize" ? LayerShell.Window.LayerTop : LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
                             | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    // the keyboard only while a panel is open: an always-focusable surface would take the focus when it
    // maps (plasmashell starting) and keep it after a panel closes, eating what the user types. Opening
    // switches to on-demand and asks for the focus once that change has gone out with a frame; closing
    // switches back, and KWin hands the focus back to the window that had it.
    property bool wantsKeys: false
    LayerShell.Window.keyboardInteractivity: wantsKeys ? LayerShell.Window.KeyboardInteractivityOnDemand
                                                       : LayerShell.Window.KeyboardInteractivityNone
    property bool activatePending: false
    onFrameSwapped: if (activatePending) { activatePending = false; requestActivate() }
    LayerShell.Window.activateOnShow: false
    LayerShell.Window.wantsToBeOnActiveScreen: false

    RicePalette { id: pal; output: win.screenName; live: win.visible; ground: Prefs.ground("panels", Prefs.material(pal, "panels"), pal) }
    readonly property real ui: pal.uiScale

    // a panel of ours is open on this screen
    readonly property bool mine: Shell.kind !== "" && Shell.screen === screenName && (Shell.kind in Shell.panels)
    // ...or up to be looked at, in the Customize page's picture: it takes no keys
    readonly property var behind: Shell.behind && Shell.behind.screen === screenName && (Shell.behind.kind in Shell.panels) ? Shell.behind : null
    readonly property bool up: mine || !!behind
    // the island it grows from, in this window's coordinates; given none, or an empty one (its widget isn't laid
    // out: it would drag the sheet to the screen's edge), the status island, else the bottom centre
    function local(r) {
        if (!r || !(r.width > 0) || !(r.height > 0)) r = Shell.statusIsland(screenName)
        if (!r || !screenObj) return Qt.rect(width / 2 - 24, height - 56, 48, 40)
        return Qt.rect(r.x - screenObj.virtualX, r.y - screenObj.virtualY, r.width, r.height)
    }
    // the bar at the screen's side a spot is on, in this window's coordinates (Shell.sideBars), or null
    function localSideBar(r) {
        const b = r && screenObj ? Shell.sideBarAt(r, screenName) : null
        return b ? { edge: b.edge, x: b.x - screenObj.virtualX, y: b.y - screenObj.virtualY, width: b.width, height: b.height } : null
    }
    // follow the switchboard: open, glide to another island, switch content, close
    function sync() {
        if (behind) sheet.present(behind.kind, local(Shell.island(behind.kind, screenName)))
        else if (mine) sheet.present(Shell.kind, local(Shell.anchor))
        else sheet.dismiss()
    }
    Connections {
        target: Shell
        function onKindChanged() { win.sync() }
        function onBehindChanged() { win.sync() }
        function onScreenChanged() { win.sync() }
        function onAnchorChanged() { if (win.mine) win.sync() }
        function onPanelsChanged() { if (win.up && sheet.phase === "closed") win.sync() }
    }

    Sheet {
        id: sheet
        anchors.fill: parent
        source: k => Shell.urlOf(k, win.screenName)
        optionsOf: k => Shell.optionsOf(k)
        broken: Qt.resolvedUrl("panels/Broken.qml")
        sideBar: win.localSideBar(Qt.rect(sheet.island.x + (win.screenObj?.virtualX ?? 0), sheet.island.y + (win.screenObj?.virtualY ?? 0), sheet.island.width, sheet.island.height))
        readonly property real margin: Math.round(Tokens.space.md * win.ui)
        bounds: Qt.rect(margin, Math.round(Tokens.space.xl * win.ui), win.width - 2 * margin, win.height - Math.round(Tokens.space.xl * win.ui) - margin)
        gap: Math.round(Tokens.space.md * win.ui)
        pad: Math.round(Tokens.space.lg * win.ui)
        radius: Math.round(Tokens.radius.xl * win.ui)
        fill: pal.light ? Tokens.neutral.light : Tokens.neutral.dark
        fillAlpha: pal.light ? 0.86 : 0.8
        rimA: pal.primary
        rimB: pal.tertiary
        pal: pal
        material: Prefs.material(pal, "panels")
        liveGlass: Shell.liveGlass(win.screenName)
        props: ({ pal: pal, screenName: win.screenName, ui: win.ui })
        onPhaseChanged: {
            if (phase === "opening") { if (!win.behind) { win.wantsKeys = true; win.activatePending = true } }
            else if (phase === "closing" || phase === "closed") {
                if (phase === "closing" && win.active && !toasts.answering) Windows.giveBack()
                win.wantsKeys = toasts.answering; win.activatePending = false
            }
            if (phase === "closed" && win.active && !toasts.answering) win.handBack()
            if (phase === "closed") Reader.unwatch(sheet)
            else Reader.watch(sheet)
            if (phase === "open" && Shell.debug) console.warn("ATOM sheet live glass", glassLive)
        }
    }

    readonly property var over: sheet.shown && sheet.phase !== "closing" && screenObj && sheet.target.width > 0
        ? { x: screenObj.virtualX + sheet.target.x, y: screenObj.virtualY + sheet.target.y, width: sheet.target.width, height: sheet.target.height } : null
    onOverChanged: Shell.setSheet(screenName, over)

    // Closed with the keyboard still here (Esc, or its island clicked again): KWin keeps a layer surface
    // focused after it stops asking for the keyboard, and only re-picks the focus when a surface goes
    // away. So it goes away for a moment (once the sheet has finished closing) and comes straight back;
    // KWin gives the focus to the window that had it before (or the desktop).
    property bool handingBack: false
    function handBack() { handingBack = true; Qt.callLater(() => { handingBack = false }) }

    // what a taskbar's islands take of this screen, at the top and at the bottom
    readonly property var barRoom: {
        let top = 0, bottom = 0
        for (const k in Shell.islands) {
            if (!k.startsWith(win.screenName + "/")) continue
            const r = win.local(Shell.islands[k])
            if (r.width <= 0 || win.localSideBar(Shell.islands[k])) continue
            if (r.y + r.height / 2 < win.height / 2) top = Math.max(top, r.y + r.height)
            else bottom = Math.max(bottom, win.height - r.y)
        }
        return { top: top, bottom: bottom }
    }
    // the notification cards: on the screen you're working on, out of the status island
    Toasts {
        id: toasts
        anchors.fill: parent
        screenName: win.screenName
        pal: pal
        ui: win.ui
        readonly property var statusIsland: Shell.statusIsland(win.screenName)
        island: statusIsland ? win.local(statusIsland) : Qt.rect(win.width - Math.round(64 * win.ui), win.height - Math.round(52 * win.ui), Math.round(48 * win.ui), Math.round(36 * win.ui))
        sideBar: win.localSideBar(statusIsland)
        corner: Prefs.get("notices.corner")
        room: win.barRoom
        blocked: sheet.shown && sheet.kind === "notifications"
        avoid: sheet.shown && sheet.phase !== "closing" && !blocked ? sheet.target : null
        // an answer typed on a card takes the keyboard, and gives it back to the window that had it (or the open panel)
        onAnsweringChanged: {
            if (answering) {
                if (!win.mine) Windows.keysFrom = Windows.keyboardWindow()
                win.wantsKeys = true
                win.activatePending = true
            } else if (win.mine) sheet.forceActiveFocus()
            else if (sheet.phase === "closed" || sheet.phase === "closing") {
                if (win.active) { Windows.giveBack(); keysHome.restart() }
                win.wantsKeys = false
                win.activatePending = false
            }
        }
        material: Prefs.material(pal, "windows")     // (notifications are windows: their material on this screen)
        screenSize: Qt.size(win.width, win.height)
    }
    // (no window took it: there was none; see handBack)
    Timer { id: keysHome; interval: 250; onTriggered: if (win.active && !win.mine && !toasts.answering && sheet.phase === "closed") win.handBack() }
    readonly property int unread: Notify.unreadTotal      // (starts the notifications' memory with the shell)

    InputMask {
        window: win
        shapes: (sheet.shown && !win.behind ? [sheet.shape] : []).concat(toasts.shapes)
        onShapesChanged: {
            maskFrame.restart()
            if (Shell.debug && shapes.length === 0) console.warn("ATOM mask empty", Date.now() % 100000)
        }
    }
    // Wayland takes a new input mask with the window's next frame, and what stands still draws none: without one, a card that
    // had just come to rest took no clicks
    Timer { id: maskFrame; interval: 20; onTriggered: win.update() }
    Item {      // tests: where a click on the surface itself lands (under the panels: on top it took their presses)
        anchors.fill: parent
        z: -1
        visible: Shell.debug
        TapHandler { onTapped: (pt) => console.warn("ATOM surface tapped at", Math.round(pt.position.x), Math.round(pt.position.y), "shown", sheet.shown) }
    }
    // (no blur under live liquid glass: KWin draws the glass itself from what is behind)
    WindowBlur { window: win; screenName: win.screenName; part: "panels"; shapes: sheet.frosted && sheet.glassBlurs ? [sheet.shape] : [] }

    // a click anywhere else (another window, the bar) takes the keyboard away: the panel closes
    onActiveChanged: {
        if (Shell.debug) console.warn("ATOM sheet window", screenName, "active", active, Date.now() % 100000)
        if (!active) toasts.keysLeft()
        // (one that came up by itself as the session starts stays a moment: the apps starting with it take the keyboard)
        if (!active && mine && !(Number(Shell.args && Shell.args.hold) > Date.now())) Shell.close()
    }
}
