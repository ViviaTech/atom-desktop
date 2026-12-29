import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Window
import org.kde.layershell as LayerShell
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import Atom.Native
import Rice

// Game Keeper's game menu (Shell kind "gamemenu"), the Atom lab's "Menu · tiles" (studies/gamekeeper.html v1):
// over the game it was opened for, on that game's screen, the game blurred and dimmed behind a card of glass. The
// game's art fades into the card's top, its name big, how long it has run and on which Proton, live numbers (fps
// when Game Keeper logs them, shaders compiling, the GPU's heat and memory), Game Keeper's notice for this game,
// then eight tiles: Resume, Use the pointer (the controller daemon's choice for this window), Windows (a row: the
// desktop, the other windows), Launcher (B comes back here: Shell.under), Game tools (a row: a screenshot, Steam's
// overlay, MangoHud, GPU Screen Recorder), Close game (as if you quit it), Force quit (hold A or Enter 3 s: a red
// ring runs round it, then `gamekeeper kill` ends the game's whole process tree), Power (the power page; back here).
// Opened by Guide held on a game (bin/pad.py, which grabs the controller while this is open and sends it as keys:
// the game sees nothing) and Meta+Esc (pad.py menu). Mapped only while open; the menu's data comes from
// `gamekeeper menu --json` (atom/gamekeeper/ui.py), again every 3 s while open.
// Under the nested tests (Shell.debug) nothing is ended or sent: "ATOM gamemenu run <what>" says what would have been.
Window {
    id: gm
    required property var screenObj
    readonly property string screenName: screenObj ? screenObj.name : ""

    screen: screenObj
    x: screenObj ? screenObj.virtualX : 0
    y: screenObj ? screenObj.virtualY : 0
    width: screenObj ? screenObj.width : 0
    height: screenObj ? screenObj.height : 0
    onScreenChanged: if (screenObj && screen?.name !== screenObj.name) screen = screenObj
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint
    title: wanted ? Shell.nameOf("gamemenu") : ""
    visible: phase !== "closed"

    LayerShell.Window.scope: "utility"      // (a known scope: an unknown one makes KWin call it a normal window)
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay        // (over a fullscreen game)
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
                             | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: wanted ? LayerShell.Window.KeyboardInteractivityExclusive
                                                    : LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: wanted
    LayerShell.Window.wantsToBeOnActiveScreen: false

    RicePalette { id: pal; output: gm.screenName; live: gm.visible }
    readonly property real ui: Math.max(1, pal.uiScale)
    function u(n) { return Math.round(n * ui) }
    readonly property color lens: C.mix(pal.fg, pal.primary, 0.12)
    readonly property color glassInk: C.alpha(pal.fg, 0.07)
    readonly property color glassInk2: C.alpha(pal.fg, 0.13)
    readonly property color rim: C.alpha(pal.fg, 0.11)
    readonly property string bin: sh.home + "/.config/plasma-rice/bin/gamekeeper"

    // ------------------------------------------------------------------ open / close
    readonly property bool wanted: Shell.kind === "gamemenu" && Shell.screen === screenName
    property string phase: "closed"
    property real p: 0                          // 0 = gone, 1 = here (one clock each way)
    NumberAnimation { id: inClock; target: gm; property: "p"; to: 1; duration: Tokens.ms(460)
                      easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn
                      onFinished: if (gm.phase === "opening") gm.phase = "open" }
    NumberAnimation { id: outClock; target: gm; property: "p"; to: 0; duration: Tokens.ms(220); easing.type: Easing.InOutQuad
                      onFinished: if (gm.phase === "closing") gm.phase = "closed" }
    onWantedChanged: wanted ? begin() : end()
    function begin() {
        const a = Shell.args || {}
        const w = a.window || {}
        if (String(w.id || "") !== String(win.id || "") || String(w.pid || 0) !== String(win.pid || 0)) info = ({})
        win = w
        hasPad = a.pad !== false
        pointer = !!a.pointer
        input = a.input === "keys" ? "keys" : "pad"
        lastPt = null
        cancelHold()
        if (view !== "tiles") { view = "tiles"; sel = 0 }
        if (phase === "closed") { p = 0; sel = 0 }
        now = Date.now()
        refresh()
        outClock.stop()
        phase = "opening"
        inClock.restart()
        Qt.callLater(() => content.forceActiveFocus())
        if (Shell.debug) console.warn("ATOM gamemenu open", JSON.stringify(win), "pad", hasPad, "pointer", pointer)
    }
    function end() {
        cancelHold()
        if (phase === "closed" || phase === "closing") return
        inClock.stop()
        phase = "closing"
        outClock.restart()
    }
    onPhaseChanged: {
        if (phase === "closed") Reader.unwatch(content)
        else Reader.watch(content)
        if (phase === "closed") restTimer.restart()
        else { restTimer.stop(); idle = false }
        if (Shell.debug) console.warn("ATOM gamemenu", screenName, "phase", phase)
        if (Shell.debug && phase === "open") Qt.callLater(logTiles)
    }

    // ------------------------------------------------------------------ what it shows
    property var win: ({})                      // the game's window: { id, pid, cls, caption, screen } (pad.py's)
    property bool hasPad: true                  // the controller daemon opened it (it can give the window the pointer)
    property bool pointer: false                // the window has the pointer now (desktop mode)
    property string input: "pad"                // pad | keys | pointer: what the hints show
    property var info: ({})                     // `gamekeeper menu --json`
    property double now: Date.now()
    Timer { interval: 3000; repeat: true; running: gm.wanted; onTriggered: gm.refresh() }
    Timer { interval: 20000; repeat: true; running: gm.wanted; onTriggered: gm.now = Date.now() }
    readonly property string appidGuess: { const m = /^steam_app_(\d+)$/.exec(String(win.cls || "")); return m ? m[1] : "" }
    function refresh() {
        sh.exec("gkmenu", [bin, "menu", "--json", "--pid", String(win.pid || 0), "--appid", appidGuess])
    }
    RiceShell {
        id: sh
        onNewData: (source, d) => {
            if (source.indexOf("#gkmenu") >= 0 && gm.wanted) {
                try { gm.info = JSON.parse(d["stdout"] || "{}") || {} } catch (e) { console.warn("ATOM gamemenu: bad data", e) }
            }
            disconnectSource(source)
        }
    }
    readonly property string gameName: info.name || String(win.caption || "") || "Your game"
    readonly property var live: info.live || ({})
    readonly property string art: (info.art && (info.art.hero || info.art.header)) ? "file://" + (info.art.hero || info.art.header) : ""
    function dur(s) {
        const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60)
        return h ? h + " h " + m + " min" : m ? m + " min" : "a moment"
    }
    readonly property string playing: info.since ? dur(Math.max(0, now / 1000 - info.since)) : ""
    readonly property var stats: {
        const out = [], v = live
        if (v.fps) out.push({ icon: "speed", text: v.fps + " fps" })
        if (v.compiling) out.push({ icon: "deployed_code", text: "Shaders compiling", warm: true })
        if (v.gpuTemp) out.push({ icon: "thermostat", text: "GPU " + v.gpuTemp + " °C", warm: v.gpuTemp >= 87 })
        if (v.vramMiB && v.vramTotalMiB) out.push({ icon: "memory", text: "VRAM " + (v.vramMiB / 1024).toFixed(1) + " of " + Math.round(v.vramTotalMiB / 1024) + " GB" })
        if (info.cache) out.push({ icon: "cached", text: info.cache })
        return out
    }

    // ------------------------------------------------------------------ the tiles, and the two rows they open
    readonly property bool keysIn: input === "keys"
    readonly property var acts: [
        { id: "resume", icon: "play_arrow", label: "Resume", sub: keysIn ? "Esc does the same" : "B does the same", primary: true },
        hasPad ? (pointer ? { id: "pointer", icon: "stadia_controller", label: "Controller to the game", sub: "It gets the buttons back" }
                          : { id: "pointer", icon: "mouse", label: "Use the pointer", sub: "For this window, until it closes" })
               : { id: "shot", icon: "screenshot_monitor", label: "Screenshot", sub: "The game as it is now" },
        { id: "windows", icon: "select_window", label: "Windows", sub: "The desktop · other windows" },
        { id: "launcher", icon: "apps", label: "Launcher", sub: keysIn ? "Esc brings you back here" : "B brings you back here" },
        { id: "tools", icon: "tune", label: "Game tools", sub: toolsLine },
        { id: "close", icon: "close", label: "Close game", sub: "As if you quit it" },
        { id: "kill", icon: "dangerous", label: "Force quit", sub: (keysIn ? "Hold Enter" : "Hold A") + " · for a frozen game", danger: true },
        { id: "power", icon: "power_settings_new", label: "Power", sub: "Sleep · restart · shut down" },
    ]
    readonly property var tools: {
        const t = info.tools || {}, out = [{ id: "shot", icon: "screenshot_monitor", label: "Screenshot", sub: "Saved to Pictures" }]
        if (hasPad && info.appid) out.push({ id: "overlay", icon: "forum", label: "Steam overlay", sub: "Friends, guides, the browser" })
        if (hasPad && t.mangohud) out.push({ id: "hud", icon: "monitoring", label: "Performance overlay", sub: "MangoHud on or off" })
        if (hasPad && t.gsr) out.push({ id: "record", icon: "screen_record", label: "Recording", sub: "GPU Screen Recorder" })
        return out
    }
    readonly property string toolsLine: tools.map(t => t.id === "shot" ? "Screenshot" : t.id === "overlay" ? "overlay" : t.id === "hud" ? "MangoHud" : "record").join(" · ")
    property string view: "tiles"               // tiles | windows | tools
    property int sel: 0
    readonly property string onto: { const it = phase === "open" ? items[sel] : null; return it ? [it.label || it.title, it.sub, "button"].filter(w => w).join(", ") : "" }
    onOntoChanged: if (onto) Reader.say(col, onto)
    property var wins: []                       // the Windows row: { desk } | { ids, title, sub, icon }
    readonly property var items: view === "tiles" ? acts : view === "tools" ? tools : wins
    readonly property int cols: view === "tiles" ? 4 : Math.max(1, items.length)

    function move(dx, dy) {
        if (holding) return
        const n = items.length
        if (view === "tiles") {
            const c = sel % 4, r = Math.floor(sel / 4)
            sel = Math.max(0, Math.min(1, r + dy)) * 4 + Math.max(0, Math.min(3, c + dx))
        } else sel = Math.max(0, Math.min(n - 1, sel + dx))
    }
    function back() {
        if (holding) { cancelHold(); return }
        if (view !== "tiles") { const from = view; view = "tiles"; sel = acts.findIndex(a => a.id === from); return }
        resume()
    }

    // the game's window in Plasma's task list (by KWin's id, else its process)
    readonly property var tasks: Windows.tasks
    function gameRow() {
        const R = TaskManager.AbstractTasksModel
        let byPid = -1
        for (let i = 0; i < tasks.count; i++) {
            const idx = tasks.index(i, 0)
            if (tasks.data(idx, R.IsWindow) !== true) continue
            if (win.id && Windows.idsAt(idx).indexOf(String(win.id)) >= 0) return i
            if (byPid < 0 && win.pid > 0 && tasks.data(idx, R.AppPid) === win.pid) byPid = i
        }
        return byPid
    }
    function rowOf(ids) {
        for (let i = 0; i < tasks.count; i++)
            if (Windows.idsAt(tasks.index(i, 0)).some(x => ids.indexOf(x) >= 0)) return i
        return -1
    }
    function windowsRow() {
        const R = TaskManager.AbstractTasksModel, g = gameRow(), out = [{ desk: true, title: "The desktop", sub: "Every window here minimized" }]
        for (let i = 0; i < tasks.count && out.length < 5; i++) {
            const idx = tasks.index(i, 0)
            if (i === g || tasks.data(idx, R.IsWindow) !== true || tasks.data(idx, R.SkipTaskbar) === true) continue
            out.push({ ids: Windows.idsAt(idx), title: String(tasks.data(idx, Qt.DisplayRole) || ""),
                       sub: String(tasks.data(idx, R.AppName) || ""), icon: tasks.data(idx, Qt.DecorationRole) })
        }
        return out
    }

    function act(i) {
        const it = items[i]
        if (!it) return
        sel = i
        if (view === "windows") { pickWindow(it); return }
        if (view === "tools") { tool(it.id); return }
        switch (it.id) {
        case "resume": resume(); break
        case "pointer":
            Pad.choose(String(win.id || ""), pointer ? "game" : "desktop")
            resume()
            break
        case "shot": tool("shot"); break
        case "windows": wins = windowsRow(); view = "windows"; sel = 0; break
        case "tools": view = "tools"; sel = 0; break
        case "launcher": Shell.open("launcher", screenName, null, { input: input === "pointer" ? "pointer" : input }); break
        case "close": closeGame(); break
        case "kill": startHold(); break
        case "power": Shell.open("power", screenName, null); break
        }
    }
    function resume() {
        const r = gameRow()
        Shell.close("gamemenu")
        if (r >= 0) Windows.bringUp(tasks.index(r, 0))
    }
    function closeGame() {
        const r = gameRow()
        Shell.close("gamemenu", true)
        if (Shell.debug) { console.warn("ATOM gamemenu run close", r); return }
        if (r >= 0) tasks.requestClose(tasks.index(r, 0))
    }
    function pickWindow(w) {
        const R = TaskManager.AbstractTasksModel, g = gameRow()
        Shell.close("gamemenu", true)
        if (w.desk) {           // (every window on this screen goes down, the game too, wherever it is)
            const own = g >= 0 && tasks.data(tasks.index(g, 0), R.IsMinimized) !== true ? Windows.idsAt(tasks.index(g, 0))[0] : ""
            const down = Windows.putAway(screenName)
            if (own && down.indexOf(own) < 0) tasks.requestToggleMinimized(tasks.index(g, 0))
            return
        }
        if (g >= 0 && tasks.data(tasks.index(g, 0), R.IsMinimized) !== true) tasks.requestToggleMinimized(tasks.index(g, 0))
        const r = rowOf(w.ids || [])
        if (r >= 0) Windows.bringUp(tasks.index(r, 0))
    }
    // game tools: after the menu has gone (the game has the keyboard again), so the keys reach it
    property var toolCodes: []
    function tool(id) {
        Shell.close("gamemenu")
        const r = gameRow()
        if (r >= 0) Windows.bringUp(tasks.index(r, 0))
        if (id === "shot") {
            if (Shell.debug) { console.warn("ATOM gamemenu run shot"); return }
            sh.connectSource("sleep 0.5; spectacle -b -m #shot")
            return
        }
        // Steam's overlay Shift+Tab, MangoHud's Shift_R+F12, GPU Screen Recorder's Alt+Z (evdev codes)
        toolCodes = id === "overlay" ? [42, 15] : id === "hud" ? [54, 88] : id === "record" ? [56, 44] : []
        if (toolCodes.length) toolLater.restart()
    }
    Timer { id: toolLater; interval: 400; onTriggered: Pad.tap(gm.toolCodes) }

    // force quit: a ring runs round the tile while A (Enter, the button) is held; let go before it's round, nothing
    property bool holding: false
    property real holdP: 0
    readonly property int holdMs: 3000          // a time to decide, not an animation: not scaled by Tokens.ms
    NumberAnimation { id: holdClock; target: gm; property: "holdP"; from: 0; to: 1; duration: gm.holdMs
                      onFinished: if (gm.holding && gm.holdP >= 1) gm.forceQuit() }
    function startHold() {
        if (holding) return
        holding = true
        holdP = 0
        holdClock.restart()
        if (Shell.debug) console.warn("ATOM gamemenu hold", Date.now() % 100000)
    }
    function cancelHold() {
        if (!holding) return
        holding = false
        holdClock.stop()
        holdP = 0
        if (Shell.debug) console.warn("ATOM gamemenu hold cancelled", Date.now() % 100000)
    }
    function forceQuit() {
        const pid = Number(win.pid || 0)
        holding = false
        Shell.close("gamemenu", true)
        if (Shell.debug) { console.warn("ATOM gamemenu run kill", pid); return }
        if (pid > 0) sh.exec("gkkill", [bin, "kill", String(pid)])
    }

    // ------------------------------------------------------------------ the look
    // the game, blurred (KWin, behind the whole window) and dimmed around the card; the blur spreads from the centre
    readonly property real cardW: Math.min(u(1180), width - u(48))
    readonly property real fit: Math.min(1, (height - u(48)) / Math.max(1, card.implicitHeight))
    readonly property real cardS: fit * M.lerp(0.965, 1, p)
    readonly property rect cardRect: Qt.rect((width - cardW * cardS) / 2, (height - card.implicitHeight * cardS) / 2,
                                             cardW * cardS, card.implicitHeight * cardS)
    Backdrop {
        anchors.fill: parent
        window: gm
        pal: pal
        style: "clear"
        grainy: false
        veil: 0
        radius: gm.p >= 1 ? -1 : Math.hypot(gm.width, gm.height) / 2 * gm.p
        visible: gm.phase !== "closed" && gm.p > 0.01
    }
    Shape {         // the dim: everywhere but under the card (the card's glass is lighter than what's around it)
        anchors.fill: parent
        opacity: gm.p
        visible: gm.phase !== "closed"
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: C.alpha(pal.surfaceLowest, pal.light ? 0.5 : 0.58)
            strokeColor: "transparent"
            fillRule: ShapePath.OddEvenFill
            PathRectangle { x: 0; y: 0; width: gm.width; height: gm.height }
            PathRectangle { x: gm.cardRect.x; y: gm.cardRect.y; width: gm.cardRect.width; height: gm.cardRect.height
                            radius: gm.u(30) * gm.cardS }
        }
    }
    MouseArea {         // a click on the dimmed game: back to it
        anchors.fill: parent
        enabled: gm.phase === "open" || gm.phase === "opening"
        onClicked: gm.resume()
    }
    HoverHandler {      // the pointer counts once it really moves (one where the menu opens isn't a move)
        onPointChanged: {
            const q = point.position
            if (gm.lastPt && Math.hypot(q.x - gm.lastPt.x, q.y - gm.lastPt.y) > 3) gm.input = "pointer"
            if (!gm.lastPt || gm.input === "pointer") gm.lastPt = Qt.point(q.x, q.y)
        }
    }
    property var lastPt: null

    Item {
        id: content
        anchors.fill: parent
        visible: gm.phase !== "closed"
        focus: true
        Keys.onPressed: event => {
            const k = event.key
            if (event.isAutoRepeat && (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space)) { event.accepted = true; return }
            if (gm.input === "pointer") gm.input = "keys"
            if (k === Qt.Key_Escape || k === Qt.Key_Back) gm.back()
            else if (k === Qt.Key_Left) gm.move(-1, 0)
            else if (k === Qt.Key_Right) gm.move(1, 0)
            else if (k === Qt.Key_Up) gm.move(0, -1)
            else if (k === Qt.Key_Down) gm.move(0, 1)
            else if (k === Qt.Key_Tab) gm.move(1, 0)
            else if (k === Qt.Key_Backtab) gm.move(-1, 0)
            else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) gm.act(gm.sel)
            else return
            event.accepted = true
        }
        Keys.onReleased: event => {
            const k = event.key
            if (!event.isAutoRepeat && (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) && gm.holding) {
                gm.cancelHold()
                event.accepted = true
            }
        }

        RectangularShadow {     // it stands off the game
            x: gm.cardRect.x; y: gm.cardRect.y; width: gm.cardRect.width; height: gm.cardRect.height
            radius: gm.u(30) * gm.cardS
            offset.y: gm.u(40)
            blur: gm.u(120)
            spread: -gm.u(10)
            color: Qt.rgba(0, 0, 0, 0.55 * gm.p)
        }
        Item {
            id: card
            width: gm.cardW
            implicitHeight: col.implicitHeight
            height: implicitHeight
            anchors.centerIn: parent
            scale: gm.cardS
            opacity: gm.p
            Glass {         // the windows' material on this screen (Blur: obsidian over the game's blur)
                anchors.fill: parent
                radius: gm.u(30)
                fill: pal.light ? "#ffffff" : pal.surfaceLowest
                fillAlpha: pal.light ? 0.55 : 0.64
                rimA: pal.primary
                rimB: pal.tertiary
                rimAlpha: 0.55
                sheen: 0.04
                lift: 0
                pal: pal
                readonly property string mat: Prefs.material(pal, "windows")
                material: mat
                area: "windows"
                screenSize: Qt.size(gm.width, gm.height)
                screenPos: Qt.point(gm.cardRect.x, gm.cardRect.y)
                live: LiveGlass.available
            }
            MouseArea { anchors.fill: parent }     // (clicks on the card's bare glass don't fall through to the dim)

            // the game's art, fading into the glass (rounded at the card's top)
            Item {
                id: band
                width: parent.width
                height: gm.u(300)
                visible: false
                layer.enabled: gm.art !== ""
                Image {
                    id: hero
                    source: gm.art
                    asynchronous: true
                    cache: true
                    retainWhileLoading: true
                    smooth: true
                    sourceSize.width: Math.round(band.width * (gm.devicePixelRatio || 1))
                    readonly property real s: implicitWidth > 0 ? Math.max(band.width / implicitWidth, band.height / implicitHeight) : 1
                    width: implicitWidth * s
                    height: implicitHeight * s
                    x: (band.width - width) / 2
                    y: (band.height - height) * 0.3
                }
            }
            Rectangle {
                id: bandMask
                width: band.width; height: band.height
                visible: false
                layer.enabled: true
                radius: gm.u(30)
                gradient: Gradient {
                    GradientStop { position: 0; color: "white" }
                    GradientStop { position: 0.3; color: "white" }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
            MultiEffect {
                source: band
                width: band.width; height: band.height
                visible: gm.art !== "" && hero.status === Image.Ready
                autoPaddingEnabled: false
                maskEnabled: true
                maskSource: bandMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }

            Column {
                id: col
                width: parent.width
                Item { width: 1; height: gm.art !== "" ? gm.u(132) : gm.u(40) }
                // the head: its name, how long, on what; the live numbers
                Column {
                    x: gm.u(44)
                    width: parent.width - 2 * gm.u(44)
                    spacing: 0
                    Text {
                        width: parent.width
                        text: gm.gameName
                        color: pal.fg
                        elide: Text.ElideRight
                        font.family: Tokens.font.display
                        font.weight: Font.DemiBold
                        font.pixelSize: gm.u(58)
                        font.letterSpacing: -0.6 * gm.ui
                        style: Text.Raised
                        styleColor: Qt.rgba(0, 0, 0, pal.light ? 0 : 0.25)
                    }
                    Item { width: 1; height: gm.u(10) }
                    Text {
                        width: parent.width
                        visible: text !== ""
                        text: [gm.playing ? "Playing for <b>" + gm.playing + "</b>" : "", gm.info.tool || ""].filter(x => x).join("  ·  ")
                        textFormat: Text.StyledText
                        color: pal.fgDim
                        elide: Text.ElideRight
                        font.family: Tokens.font.ui
                        font.weight: Font.Medium
                        font.pixelSize: gm.u(16)
                    }
                    Item { width: 1; height: gm.stats.length ? gm.u(22) : 0 }
                    Flow {
                        width: parent.width
                        spacing: gm.u(10)
                        Repeater {
                            model: gm.stats
                            delegate: Rectangle {
                                id: chip
                                required property var modelData
                                width: chipRow.implicitWidth + 2 * gm.u(15)
                                height: gm.u(36)
                                radius: height / 2
                                color: gm.glassInk
                                border.width: 1
                                border.color: gm.rim
                                Row {
                                    id: chipRow
                                    anchors.centerIn: parent
                                    spacing: gm.u(8)
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: chip.modelData.icon
                                        color: chip.modelData.warm ? pal.orange : pal.fgDim
                                        font.family: Tokens.font.icons
                                        font.pixelSize: gm.u(19)
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: chip.modelData.text
                                        color: pal.fg
                                        font.family: Tokens.font.ui
                                        font.weight: Font.Medium
                                        font.pixelSize: gm.u(14.5)
                                    }
                                    Rectangle {
                                        visible: !!chip.modelData.warm
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: gm.u(7); height: width; radius: width / 2
                                        color: pal.orange
                                    }
                                }
                            }
                        }
                    }
                }
                // Game Keeper's word about this game
                Item { width: 1; height: notice.visible ? gm.u(18) : 0 }
                Rectangle {
                    id: notice
                    visible: !!gm.info.notice
                    x: gm.u(44)
                    width: parent.width - 2 * gm.u(44)
                    height: visible ? noteRow.implicitHeight + 2 * gm.u(15) : 0
                    radius: gm.u(18)
                    color: C.alpha(pal.primary, 0.11)
                    border.width: 1
                    border.color: C.alpha(pal.primary, 0.26)
                    Row {
                        id: noteRow
                        x: gm.u(18); y: gm.u(15)
                        spacing: gm.u(14)
                        Text {
                            text: gm.info.notice ? gm.info.notice.icon : ""
                            color: pal.primary
                            font.family: Tokens.font.icons
                            font.pixelSize: gm.u(22)
                        }
                        Column {
                            width: notice.width - gm.u(18) * 2 - gm.u(22) - gm.u(14)
                            spacing: gm.u(3)
                            Text { text: "GAME KEEPER"; color: pal.primary; font.family: Tokens.font.ui; font.weight: Font.DemiBold
                                   font.pixelSize: gm.u(11.5); font.letterSpacing: 1.2 * gm.ui; bottomPadding: gm.u(3) }
                            Text { width: parent.width; text: gm.info.notice ? gm.info.notice.title : ""; color: pal.fg; wrapMode: Text.Wrap
                                   font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gm.u(15.5) }
                            Text { width: parent.width; text: gm.info.notice ? gm.info.notice.body : ""; color: pal.fgDim; wrapMode: Text.Wrap
                                   font.family: Tokens.font.ui; font.pixelSize: gm.u(14); lineHeight: 1.1 }
                        }
                    }
                }
                Item { width: 1; height: gm.u(26) }
                // the tiles (or the row one of them opened)
                Text {
                    x: gm.u(44)
                    visible: gm.view !== "tiles"
                    text: gm.view === "windows" ? "WINDOWS · PICK ONE, THE GAME MINIMIZES" : "GAME TOOLS · THE MENU CLOSES FIRST"
                    color: pal.fgDim
                    font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gm.u(11.5); font.letterSpacing: 1.2 * gm.ui
                    bottomPadding: gm.u(14)
                }
                Grid {
                    id: grid
                    x: gm.u(44)
                    columns: gm.view === "tiles" ? 4 : 5
                    columnSpacing: gm.u(16)
                    rowSpacing: gm.u(16)
                    readonly property real cellW: (col.width - 2 * gm.u(44) - (columns - 1) * columnSpacing) / columns
                    Repeater {
                        id: tilesRep
                        model: gm.items
                        delegate: Item {
                            id: tile
                            required property var modelData
                            required property int index
                            readonly property bool lit: gm.sel === index
                            readonly property bool row: gm.view !== "tiles"
                            readonly property bool primary: !!modelData.primary
                            readonly property bool danger: !!modelData.danger
                            readonly property bool ringing: danger && gm.holding
                            width: grid.cellW
                            height: row ? gm.u(196) : gm.u(138)
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.label || modelData.title || ""
                            Accessible.description: danger && !row ? "Hold to force it to quit" : modelData.sub || ""
                            Accessible.onPressAction: if (!danger) gm.act(index)
                            transform: Translate { y: tile.lit ? -gm.u(2) : 0; Behavior on y { NumberAnimation { duration: Tokens.ms(170); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } } }

                            RectangularShadow {     // its light, when focused
                                anchors.fill: parent
                                radius: gm.u(22)
                                offset.y: gm.u(14)
                                blur: gm.u(44)
                                spread: -gm.u(8)
                                color: C.alpha(tile.danger ? pal.red : pal.primary, 0.3)
                                opacity: tile.lit ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Tokens.ms(170) } }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: gm.u(22)
                                color: tile.lit ? gm.glassInk2 : gm.glassInk
                                border.width: tile.primary ? 0 : 1
                                border.color: gm.rim
                                gradient: tile.primary ? primaryFill : null
                                Behavior on color { ColorAnimation { duration: Tokens.ms(170) } }
                                clip: true
                                Gradient {
                                    id: primaryFill
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: pal.primary }
                                    GradientStop { position: 1; color: pal.tertiary }
                                }
                                // a window's picture (the Windows row): its icon on a darker plate
                                Rectangle {
                                    visible: tile.row && gm.view === "windows"
                                    width: parent.width; height: parent.height - gm.u(66)
                                    color: C.alpha(pal.surfaceLowest, 0.45)
                                    Kirigami.Icon {
                                        anchors.centerIn: parent
                                        width: gm.u(58); height: width
                                        visible: !tile.modelData.desk && !!tile.modelData.icon
                                        source: tile.modelData.icon || ""
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        visible: !!tile.modelData.desk
                                        text: "desktop_windows"
                                        color: pal.fgDim
                                        font.family: Tokens.font.icons
                                        font.pixelSize: gm.u(52)
                                    }
                                }
                            }
                            Rectangle {     // the focus ring
                                anchors.fill: parent
                                anchors.margins: -gm.u(2.5)
                                radius: gm.u(22) + gm.u(2.5)
                                color: "transparent"
                                border.width: Math.max(2, gm.u(2.5))
                                border.color: tile.danger ? pal.red : gm.lens
                                opacity: tile.lit && !tile.ringing ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Tokens.ms(170) } }
                            }
                            // its icon (Force quit's in the ring that runs while it's held)
                            Item {
                                visible: !(tile.row && gm.view === "windows")
                                x: gm.u(22); y: gm.u(20)
                                width: gm.u(40); height: width
                                Shape {
                                    anchors.fill: parent
                                    visible: tile.danger
                                    preferredRendererType: Shape.CurveRenderer
                                    ShapePath {
                                        strokeColor: C.alpha(pal.red, tile.ringing ? 0.25 : 0)
                                        strokeWidth: Math.max(2, gm.u(3))
                                        fillColor: "transparent"
                                        PathAngleArc { centerX: gm.u(20); centerY: gm.u(20); radiusX: gm.u(18); radiusY: gm.u(18); startAngle: -90; sweepAngle: 360 }
                                    }
                                    ShapePath {
                                        strokeColor: tile.ringing && gm.holdP > 0 ? pal.red : "transparent"   // no round-cap dot at rest
                                        strokeWidth: Math.max(2, gm.u(3))
                                        fillColor: "transparent"
                                        capStyle: ShapePath.RoundCap
                                        // a whole circle trimmed to the progress (like the power page's ring):
                                        // a bound sweepAngle didn't redraw under the curve renderer
                                        trim.start: 0
                                        trim.end: tile.ringing ? gm.holdP : 0
                                        PathAngleArc { centerX: gm.u(20); centerY: gm.u(20); radiusX: gm.u(18); radiusY: gm.u(18); startAngle: -90; sweepAngle: 360 }
                                    }
                                }
                                Text {
                                    anchors.centerIn: parent
                                    anchors.horizontalCenterOffset: tile.danger ? 0 : -gm.u(3)
                                    text: tile.modelData.icon || ""
                                    color: tile.primary ? C.alpha(pal.primaryInk, 0.8)
                                         : tile.danger && tile.lit ? pal.red
                                         : tile.lit ? pal.fg : pal.fgDim
                                    font.family: Tokens.font.icons
                                    font.pixelSize: tile.danger ? gm.u(26) : gm.u(34)
                                    Behavior on color { ColorAnimation { duration: Tokens.ms(170) } }
                                }
                            }
                            Column {
                                x: tile.row ? gm.u(16) : gm.u(22)
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: tile.row ? gm.u(15) : gm.u(20)
                                width: parent.width - 2 * x
                                spacing: gm.u(4)
                                Text {
                                    width: parent.width
                                    text: tile.ringing ? (gm.holdP >= 1 ? "Closing it…" : "Keep holding") : tile.modelData.label || tile.modelData.title || ""
                                    color: tile.primary ? pal.primaryInk : tile.danger && tile.lit ? pal.red : pal.fg
                                    elide: Text.ElideRight
                                    font.family: Tokens.font.ui
                                    font.weight: Font.DemiBold
                                    font.pixelSize: tile.row ? gm.u(15) : gm.u(18)
                                }
                                Text {
                                    width: parent.width
                                    text: tile.modelData.sub || ""
                                    color: tile.primary ? C.alpha(pal.primaryInk, 0.75) : pal.fgDim
                                    elide: Text.ElideRight
                                    font.family: Tokens.font.ui
                                    font.pixelSize: tile.row ? gm.u(13) : gm.u(13.5)
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: if (gm.input === "pointer" && !gm.holding) gm.sel = tile.index
                                onPressed: if (tile.danger && !tile.row) { gm.sel = tile.index; gm.startHold() }
                                onReleased: if (tile.danger && !tile.row) gm.cancelHold()
                                onCanceled: if (tile.danger && !tile.row) gm.cancelHold()
                                onClicked: if (!(tile.danger && !tile.row)) gm.act(tile.index)
                            }
                        }
                    }
                }
                // the keys or buttons in use (nothing for the pointer)
                Item {
                    width: parent.width
                    height: gm.u(28) + gm.u(26) + gm.u(30)
                    Row {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -gm.u(1)
                        spacing: gm.u(24)
                        visible: gm.input !== "pointer"
                        Repeater {
                            model: {
                                const pad = !gm.keysIn, it = gm.items[gm.sel] || {}
                                if (gm.view !== "tiles") return pad ? [["✥", "Move"], ["A", gm.view === "windows" ? "Switch to it" : "Use it"], ["B", "Back"]]
                                                                    : [["←→", "Move"], ["Enter", gm.view === "windows" ? "Switch to it" : "Use it"], ["Esc", "Back"]]
                                if (it.id === "kill") return pad ? [["A", "Hold to force quit"], ["B", "Resume"]] : [["Enter", "Hold to force quit"], ["Esc", "Resume"]]
                                return pad ? [["✥", "Move"], ["A", "Select"], ["B", "Resume"]] : [["←→↑↓", "Move"], ["Enter", "Select"], ["Esc", "Resume"]]
                            }
                            delegate: Row {
                                id: hint
                                required property var modelData
                                spacing: gm.u(8)
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(gm.u(26), kt.implicitWidth + gm.u(12))
                                    height: gm.u(26)
                                    radius: height / 2
                                    color: gm.glassInk2
                                    Text { id: kt; anchors.centerIn: parent; text: hint.modelData[0]; color: pal.fg; font.family: Tokens.font.ui
                                           font.weight: Font.DemiBold; font.pixelSize: gm.u(12.5) }
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: hint.modelData[1]
                                    color: pal.fgDim
                                    font.family: Tokens.font.ui
                                    font.weight: Font.Medium
                                    font.pixelSize: gm.u(14)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    // where the tiles sit (the nested tests click them)
    function logTiles() {
        for (let i = 0; i < tilesRep.count; i++) {
            const t = tilesRep.itemAt(i)
            if (!t) continue
            const q = t.mapToItem(null, t.width / 2, t.height / 2)
            console.warn("ATOM gamemenu tile", items[i].id || i, "at", Math.round(gm.x + q.x), Math.round(gm.y + q.y))
        }
    }

    // its video memory goes back as the power page's does: after 10 minutes closed
    property bool idle: false
    Timer { id: restTimer; interval: 10 * 60 * 1000; onTriggered: gm.idle = true }
    WindowRest {
        window: gm
        resting: gm.phase === "closed" && gm.idle
    }
}
