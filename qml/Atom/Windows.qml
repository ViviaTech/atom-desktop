pragma Singleton
import QtQuick
import QtCore
import org.kde.taskmanager as TaskManager
import Rice

// What the windows are doing, for the shell: which screen holds the active window (notifications go
// there), the active app (its unread notifications count as seen), and the screens a fullscreen window
// covers (the shell's surfaces step aside there, so games keep direct scan-out), what docks a taskbar
// (maximized windows, tiling with a window open, a window under the bar's strip), the windows the launcher puts
// away and brings back, and who gets the keyboard back.
// Two models for every widget: `desk`, the windows on the screens now (each screen's current virtual desktop, this
// activity, not minimized), read again when something in it changes; and `tasks`, every window, read only when
// someone asks for one of them.
Item {
    id: w
    visible: false

    readonly property var screens: Array.prototype.slice.call(Qt.application.screens)
    property string activeScreen: ""            // screen name of the active window ("" = none)
    property string activeApp: ""               // its app id, lower case
    // the screens a fullscreen window covers: KWin's own answer when its rice_islands script is running (a
    // fullscreen window IN FRONT of the bar, Shell.bar.covered; the same answer that moves the islands), else
    // this model's guess (`fullscreen`: the top window there is fullscreen or covers the whole screen)
    property var fullscreen: ({})               // screen name -> true (the guess)
    function isFullscreen(name) {
        const b = Shell.bar
        return b && b.covered ? b.covered.indexOf(name) >= 0 : fullscreen[name] === true
    }
    // Is that a game's window, by its app's id and process? As the controller's daemon has it (bin/pad.py is_game): Steam's, Proton's and
    // Wine's, Lutris's, Heroic's, gamescope's; most say so in their process's environment. `then(yes)` is told, at once or a moment later.
    // One started by itself that's none of those can't be told from any other app. (A command, once for a window that goes fullscreen:
    // XMLHttpRequest reads only the first 4 kB of a file of /proc.)
    function isGame(app, pid, then) {
        const id = String(app || "").toLowerCase().replace(/\.desktop$/, "")
        if (/^steam_app_/.test(id) || id === "gamescope" || id === "steam_proton" || /\.exe$/.test(id)) { then(true); return }
        if (!(pid > 0)) { then(false); return }
        const at = "/proc/" + Math.round(pid), tag = "#game " + Math.round(pid)
        games.told[tag] = (games.told[tag] || []).concat([then])
        if (games.told[tag].length === 1)
            games.connectSource("grep -zqE '^(SteamAppId|SteamGameId|STEAM_COMPAT_APP_ID|LUTRIS_GAME_UUID|HEROIC_APP_NAME)=(0.|[^0])' " + at + "/environ 2>/dev/null"
                                + " || readlink " + at + "/exe | grep -qiE '([.]exe|/wine[^/]*)$'; echo $? " + tag)
    }
    RiceShell {
        id: games
        property var told: ({})             // a command's tag -> who waits for its answer
        onNewData: (source, data) => {
            const tag = source.slice(source.indexOf("#game")), who = told[tag] || []
            delete told[tag]
            for (const then of who) then(String(data["stdout"] ?? "").trim() === "0")
        }
    }
    // where the windows are (not minimized), global logical rects: what sits over a spot of the desktop
    property var rects: []
    function occupied(r) {
        if (!r) return false
        return rects.some(g => g.x < r.x + r.width && r.x < g.x + g.width && g.y < r.y + r.height && r.y < g.y + g.height)
    }

    // What docks a taskbar:
    //   maximized[screen]  an app is maximized on that screen
    //   hasWindow[screen]  at least one normal window is open on that screen
    //   tiled[screen]      Krohnkite tiling is active on that screen AND hasWindow[screen] is true
    //   deskRects          the normal windows' rects, not the fullscreen ones'
    property var maximized: ({})
    property var hasWindow: ({})
    property var deskRects: []
    WatchedJson {
        id: tilingFile
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.local/state/rice/tiling.json"
    }
    readonly property var tilingScreens: tilingFile.value && tilingFile.value.available !== false && tilingFile.value.screens ? tilingFile.value.screens : ({})
    readonly property var tiled: {
        const out = {}
        for (const name in w.tilingScreens) {
            if (w.tilingScreens[name] === "tile" && w.hasWindow[name] === true)
                out[name] = true
        }
        return out
    }
    // True when any of them strictly overflows past the bar's desktop-facing edge
    // by more than `margin` px (default 2 px: touching the bar edge does NOT count as overflowing).
    function overflowsBar(r, edgeName, margin) {
        if (!r || r.width <= 0 || r.height <= 0 || !w.deskRects.length) return false
        const horiz = edgeName !== "left" && edgeName !== "right"
        const m = Math.min(margin === undefined ? 2 : margin, Math.max(0, (horiz ? r.height : r.width) - 1))
        let x0 = r.x, y0 = r.y, x1 = r.x + r.width, y1 = r.y + r.height
        if (edgeName === "top") y1 -= m
        else if (edgeName === "left") x1 -= m
        else if (edgeName === "right") x0 += m
        else y0 += m
        return w.deskRects.some(g => g.x < x1 && x0 < g.x + g.width && g.y < y1 && y0 < g.y + g.height)
    }
    function barDocked(screenName, barRect, edgeName) {
        if (!screenName) return false
        if (w.maximized[screenName] === true) return true
        if (w.tiled[screenName] === true) return true
        return w.overflowsBar(barRect, edgeName || "bottom", 2)
    }
    property TaskManager.TasksModel desk: TaskManager.TasksModel {
        id: dt
        property TaskManager.ActivityInfo activityInfo: TaskManager.ActivityInfo {}
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortLastActivated      // (the first window met on a screen is the one on top there)
        filterByScreen: false
        filterByCurrentVirtualDesktop: true
        filterByActivity: true
        activity: dt.activityInfo.currentActivity
        filterMinimized: true
        onDataChanged: (topLeft, bottomRight, roles) => w.changed(roles)     // qmllint disable signal-handler-parameters
        onRowsInserted: w.schedule()
        onRowsRemoved: w.schedule()
        onModelReset: w.schedule()
        onLayoutChanged: w.schedule()
        onActiveTaskChanged: w.schedule()
    }
    property TaskManager.TasksModel tasks: TaskManager.TasksModel {
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortLastActivated
        filterByScreen: false
        filterByVirtualDesktop: false
        filterByActivity: false
        filterHidden: false
        onRowsInserted: if (w.lost.length) Qt.callLater(w.recover)
        onModelReset: if (w.lost.length) Qt.callLater(w.recover)
    }
    readonly property var roles: {
        const R = TaskManager.AbstractTasksModel
        return [R.IsWindow, R.IsActive, R.AppId, R.ScreenGeometry, R.IsFullScreen, R.IsMaximized, R.SkipTaskbar]
    }
    // A window being dragged or resized reports every step (one per frame): those are read 25 times a second at most,
    // the last one included. Anything else is read at once.
    function changed(r) {
        if (!r || r.length === 0 || r.some(x => roles.indexOf(x) >= 0)) schedule()
        else if (r.indexOf(TaskManager.AbstractTasksModel.Geometry) >= 0 && !moving.running) moving.start()
    }
    property Timer moving: Timer { interval: 40; onTriggered: w.scan() }
    function schedule() { Qt.callLater(scan) }

    function screenAt(g) {
        if (!g) return null
        return screens.find(s => Math.abs(g.x - s.virtualX) < 2 && Math.abs(g.y - s.virtualY) < 2
                                 && Math.abs(g.width - s.width) < 2 && Math.abs(g.height - s.height) < 2) ?? null
    }
    function covers(g, s) {
        return !!g && g.x <= s.virtualX + 1 && g.y <= s.virtualY + 1
            && g.x + g.width >= s.virtualX + s.width - 1 && g.y + g.height >= s.virtualY + s.height - 1
    }
    function scan() {
        const R = TaskManager.AbstractTasksModel
        const fs = {}, rs = [], m = {}, has = {}, dr = []
        let act = "", app = ""
        for (let i = 0; i < desk.count; i++) {
            const idx = desk.index(i, 0)
            if (desk.data(idx, R.IsWindow) !== true) continue
            const g = desk.data(idx, R.Geometry), s = screenAt(desk.data(idx, R.ScreenGeometry))
            const full = desk.data(idx, R.IsFullScreen) === true, max = desk.data(idx, R.IsMaximized) === true
            const r = g && g.width > 0 && g.height > 0 ? { x: g.x, y: g.y, width: g.width, height: g.height } : null
            if (r) rs.push(r)
            if (desk.data(idx, R.SkipTaskbar) !== true) {
                if (s) has[s.name] = true
                if (s && max) m[s.name] = true
                if (r && !full) dr.push(Object.assign({ screen: s ? s.name : "" }, r))
            }
            if (!s) continue
            if (!act && desk.data(idx, R.IsActive) === true) {
                act = s.name
                app = String(desk.data(idx, R.AppId) || "").toLowerCase()
                hadKeys = { id: idsAt(idx, desk)[0] || "", at: 0 }
            }
            if (!(s.name in fs)) fs[s.name] = full || (!max && covers(g, s))
        }
        if (!act && !hadKeys.at) hadKeys = { id: hadKeys.id, at: Date.now() }
        if (act !== activeScreen) activeScreen = act
        if (app !== activeApp) activeApp = app
        if (JSON.stringify(fs) !== JSON.stringify(fullscreen)) fullscreen = fs
        if (JSON.stringify(rs) !== JSON.stringify(rects)) rects = rs
        if (JSON.stringify(m) !== JSON.stringify(maximized)) maximized = m
        if (JSON.stringify(has) !== JSON.stringify(hasWindow)) hasWindow = has
        if (JSON.stringify(dr) !== JSON.stringify(deskRects)) deskRects = dr
    }
    Component.onCompleted: { schedule(); if (Shell.hosting) recoverLater() }

    // ------------------------------------------------------------------ who gets the keyboard back
    // The window that had the keyboard when one of the shell's surfaces took it gets it back when that surface goes
    // while it still has it (a window picked meanwhile keeps it). KWin does it by itself only for a window on the
    // surface's own screen (its SeparateScreenFocus).
    property var hadKeys: ({ id: "", at: 0 })   // the last active window; `at`: when it stopped being (0: it still is)
    property string keysFrom: ""
    Connections {
        target: Shell
        function onKindChanged() {
            if (Shell.kind === "") { w.shellBusy = false; return }
            // (just now counts: a surface can take the focus a moment before; windows still put away: the launcher is
            // coming back in its other style)
            if (!w.shellBusy && !Object.keys(w.cleared).length) w.keysFrom = w.keyboardWindow()
            w.shellBusy = true
        }
        function onHostingChanged() { if (Shell.hosting) w.recoverLater() }
    }
    // the window that has the keyboard, or had it a moment ago
    function keyboardWindow() { return !hadKeys.at || Date.now() - hadKeys.at < 500 ? hadKeys.id : "" }
    property bool shellBusy: false
    property double pickedAt: 0                 // when a window was last picked (a pin, a tray icon): it gets the keyboard
    function giveBack(fallback) {
        if (Date.now() - pickedAt < 500 || tasks.data(tasks.activeTask, TaskManager.AbstractTasksModel.IsActive) === true) return
        // Not while the launcher, the power page or the Customize page is still open elsewhere (it moved to another
        // screen with the pointer), nor under Game Keeper's game menu (the power page or the launcher opened from it
        // hands back to it): it would take their keyboard
        if (Shell.alone(Shell.kind)) return
        for (const id of [keysFrom, fallback]) {
            const idx = id ? rowOf(id) : null
            // (a window of another virtual desktop would take you there)
            if (idx && here(idx)) { tasks.requestActivate(idx); return }
        }
    }
    function bringUp(idx) { pickedAt = Date.now(); tasks.requestActivate(idx) }     // a row of `tasks`, picked by the user
    function rowOf(id) {
        for (let i = 0; i < tasks.count; i++) {
            const idx = tasks.index(i, 0)
            if (idsAt(idx).indexOf(id) >= 0) return idx
        }
        return null
    }
    property TaskManager.VirtualDesktopInfo desktops: TaskManager.VirtualDesktopInfo {}
    function here(idx) {
        const R = TaskManager.AbstractTasksModel
        if (tasks.data(idx, R.IsOnAllVirtualDesktops) === true) return true
        const s = screenAt(tasks.data(idx, R.ScreenGeometry))
        const now = String((s ? desktops.currentDesktopByScreenName(s.name) : null) || desktops.currentDesktop)
        return Array.prototype.slice.call(tasks.data(idx, R.VirtualDesktops) || []).map(String).indexOf(now) >= 0
    }

    // ------------------------------------------------------------------ clearing the desk (the launcher)
    // The launcher presents itself on the bare desktop of ITS screen: the windows there, those of the virtual desktop
    // it shows, are minimized (KWin's magic lamp sends them into their Glimpse pins) and, when it closes or moves to
    // another screen, exactly those come back. The other screens keep their windows. KWin's own show-desktop
    // can't do this: it's for every screen, and it ends the moment the launcher takes the keyboard.
    property var cleared: ({})                  // screen name -> window ids minimized there, most recently used first
    onClearedChanged: keep()
    // Who holds a screen cleared (the launcher, the power page: "owner"): its windows come back only when the
    // last one lets go, and a moment later, so one handing the screen to another (the launcher's power button
    // opens the power page) doesn't bring them back in between.
    property var holders: ({})                  // screen name -> { owner: true }
    property var pending: ({})                  // screen name -> true: coming back once the handover grace is over
    property var fastPending: ({})              // screen name -> true: immediate next-turn restore (plain close / move)
    property var restoring: ({})                // screen name -> { ids, at }: recently unminimized (async re-sweep)
    function hold(scr, owner) {
        const h = Object.assign({}, holders); h[scr] = Object.assign({}, h[scr] || {}); h[scr][owner || "launcher"] = true; holders = h
        if (pending[scr]) { const p = Object.assign({}, pending); delete p[scr]; pending = p }
        if (fastPending[scr]) { const fp = Object.assign({}, fastPending); delete fp[scr]; fastPending = fp }
    }
    function idsAt(idx, model) {
        return Array.prototype.slice.call((model || tasks).data(idx, TaskManager.AbstractTasksModel.WinIdList) || []).map(String)
    }
    // Minimizes the windows on a screen (those of `only`, when given) and returns their ids
    function putAway(scr, only) {
        const R = TaskManager.AbstractTasksModel
        const out = []
        for (let i = 0; i < desk.count; i++) {
            const idx = desk.index(i, 0)
            if (desk.data(idx, R.IsWindow) !== true || desk.data(idx, R.SkipTaskbar) === true) continue
            const s = screenAt(desk.data(idx, R.ScreenGeometry)), id = idsAt(idx, desk)[0]
            if (!s || s.name !== scr || !id || (only && only.indexOf(id) < 0)) continue
            out.push(id)
            desk.requestToggleMinimized(idx)
        }
        return out
    }
    function clear(scr, owner) {
        hold(scr, owner)
        const out = putAway(scr)
        const next = Object.assign({}, cleared)
        next[scr] = (next[scr] || []).concat(out)
        cleared = next
        if (restoring[scr] && Date.now() - restoring[scr].at < 400) clearRecheck.restart()
        if (Shell.debug) console.warn("ATOM windows cleared", scr, out.length, "for", owner || "launcher")
    }
    function resweep() {
        const now = Date.now()
        let changed = false
        const nextCleared = Object.assign({}, cleared)
        const nextRestoring = Object.assign({}, restoring)
        for (const scr in nextRestoring) {
            const info = nextRestoring[scr]
            if (info && now - info.at < 400 && holders[scr]) {
                const had = nextCleared[scr] || [], out = putAway(scr, info.ids).filter(id => had.indexOf(id) < 0)
                if (out.length) {
                    nextCleared[scr] = had.concat(out)
                    changed = true
                    if (Shell.debug) console.warn("ATOM windows reswept", scr, out.length)
                }
            }
            delete nextRestoring[scr]
        }
        restoring = nextRestoring
        if (changed) cleared = nextCleared
    }
    function restore(scr, owner, immediate) {
        const h = Object.assign({}, holders)
        if (h[scr]) { h[scr] = Object.assign({}, h[scr]); delete h[scr][owner || "launcher"]; if (!Object.keys(h[scr]).length) delete h[scr] }
        holders = h
        if (h[scr]) return                      // another still holds it
        if (immediate) {
            const fp = Object.assign({}, fastPending); fp[scr] = true; fastPending = fp
            fastRestore.restart()
        } else {
            const p = Object.assign({}, pending); p[scr] = true; pending = p
            graceTimer.restart()
        }
    }
    property Timer graceTimer: Timer { interval: 140; onTriggered: { const s = Object.keys(w.pending); w.pending = ({}); w.bringBack(s) } }
    property Timer fastRestore: Timer { interval: 0; onTriggered: { const s = Object.keys(w.fastPending); w.fastPending = ({}); w.bringBack(s) } }
    property Timer clearRecheck: Timer { interval: 140; onTriggered: w.resweep() }
    function bringBack(scrs) {
        let last = ""
        for (const scr of scrs) {
            const ids = (cleared[scr] || []).slice().reverse()   // least recently used first: the most recent ends on top
            if (ids.length) {
                const r = Object.assign({}, restoring)
                r[scr] = { ids: ids.slice(), at: Date.now() }
                restoring = r
            }
            const next = Object.assign({}, cleared)
            delete next[scr]
            cleared = next
            if (Shell.debug) console.warn("ATOM windows restored", scr, ids.length)
            for (const id of ids) if (unminimize(id)) last = id
        }
        // a window brought back after the shell's surface is gone isn't activated by KWin on its own
        giveBack(last)
    }
    function unminimize(id) {
        const idx = rowOf(id)
        if (!idx || tasks.data(idx, TaskManager.AbstractTasksModel.IsMinimized) !== true) return false
        tasks.requestToggleMinimized(idx)
        return true
    }
    // If plasmashell ends with windows put away (a crash, a restart while the launcher is open), the next one brings
    // them back: their ids are kept in a file (KWin's, the same as long as it runs) and looked for as the windows show up.
    readonly property string keptFile: String(StandardPaths.writableLocation(StandardPaths.GenericStateLocation)) + "/rice/cleared-windows.json"
    property string keptText: "[]"
    property var lost: []
    function keep() {
        if (!Shell.hosting) return                  // (only the shell itself, not a test that loads this file)
        const text = JSON.stringify(lost.concat(...Object.values(cleared)))
        if (text === keptText) return
        keptText = text
        const x = new XMLHttpRequest()
        try { x.open("PUT", keptFile); x.send(text) } catch (e) { console.warn("ATOM windows: can't keep the list:", e) }
    }
    function recoverLater() {
        const x = new XMLHttpRequest()
        try { x.open("GET", keptFile, false); x.send(); lost = JSON.parse(x.responseText || "[]") } catch (e) { lost = [] }
        if (!lost.length) return
        keptText = JSON.stringify(lost)
        giveUp.start()
        Qt.callLater(recover)
    }
    property Timer giveUp: Timer { interval: 15000; onTriggered: { w.lost = []; w.keep() } }    // (closed since, or from before a login)
    function recover() {
        const found = lost.filter(id => rowOf(id))
        if (!found.length) return
        if (Shell.debug) console.warn("ATOM windows recovered", found.length)
        lost = lost.filter(id => found.indexOf(id) < 0)
        for (const id of found.reverse()) unminimize(id)
        if (!lost.length) giveUp.stop()
        keep()
    }

    // ------------------------------------------------------------------ an app's window, from its tray icon
    // A tray icon knows its app's process; the app's window has the same one (else it goes by app id).
    // Its row, most recently used first, or -1 when the app has no window (closed to the tray).
    function windowOf(pid, names) {
        const R = TaskManager.AbstractTasksModel
        const ids = (names || []).map(n => String(n || "").toLowerCase()).filter(n => n.length > 1)
        let byName = -1
        for (let i = 0; i < tasks.count; i++) {
            const idx = tasks.index(i, 0)
            if (tasks.data(idx, R.IsWindow) !== true || tasks.data(idx, R.SkipTaskbar) === true) continue
            if (pid > 0 && tasks.data(idx, R.AppPid) === pid) return i
            if (byName < 0 && ids.indexOf(String(tasks.data(idx, R.AppId) || "").toLowerCase()) >= 0) byName = i
        }
        return byName
    }
    // its app id, lower case ("" when it has no window)
    function appIdOf(pid, names) {
        const r = windowOf(pid, names)
        return r < 0 ? "" : String(tasks.data(tasks.index(r, 0), TaskManager.AbstractTasksModel.AppId) || "").toLowerCase()
    }
    // "minimized", "active", "open", or "" when it has no window
    function stateOf(pid, names) {
        const R = TaskManager.AbstractTasksModel
        const r = windowOf(pid, names)
        if (r < 0) return ""
        const idx = tasks.index(r, 0)
        return tasks.data(idx, R.IsMinimized) === true ? "minimized" : tasks.data(idx, R.IsActive) === true ? "active" : "open"
    }
    // a tray icon's click, by Glimpse's rules: a minimized or covered window comes back (activating
    // un-minimizes), the focused one goes down. false when there's no window: the app decides (it opens one)
    function summon(pid, names) {
        const R = TaskManager.AbstractTasksModel
        const r = windowOf(pid, names)
        if (r < 0) return false
        const idx = tasks.index(r, 0)
        if (tasks.data(idx, R.IsMinimized) !== true && tasks.data(idx, R.IsActive) === true) tasks.requestToggleMinimized(idx)
        else bringUp(idx)
        return true
    }

    // windows something else is bringing back (a click in Glimpse while the launcher is open): the
    // launcher's restore leaves them alone, so they come back once, on top, and get the keyboard
    function release(ids) {
        pickedAt = Date.now()
        const drop = Array.prototype.slice.call(ids || []).map(String)
        if (!drop.length) return
        const next = {}
        for (const scr in cleared) next[scr] = cleared[scr].filter(id => drop.indexOf(id) < 0)
        cleared = next
    }
}
