pragma Singleton
import QtQuick
import QtCore
import org.kde.taskmanager as TaskManager
import Rice

// What the windows are doing, for the shell: which screen holds the active window (notifications go
// there), the active app (its unread notifications count as seen), and the screens a fullscreen window
// covers (the shell's surfaces step aside there, so games keep direct scan-out). Also tracks per-screen
// docking conditions (current desktop + activity, non-minimized): maximized windows, Krohnkite tiling with
// at least one open window, and strict window overflow under a bar strip. One model for every widget; it
// re-reads only when a role it cares about changes.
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
    // where the windows are (not minimized), global logical rects: what sits over a spot of the desktop
    property var rects: []
    function occupied(r) {
        if (!r) return false
        return rects.some(g => g.x < r.x + r.width && r.x < g.x + g.width && g.y < r.y + r.height && r.y < g.y + g.height)
    }

    // Current-desktop, current-activity, non-minimized normal windows (for taskbar docking):
    //   maximized[screen]  an app is maximized on that screen
    //   hasWindow[screen]  at least one non-minimized normal window is open on that screen
    //   tiled[screen]      Krohnkite tiling is active on that screen AND hasWindow[screen] is true
    //   deskRects          non-minimized, non-fullscreen window rects on current desktop & activity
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
    // True when any non-minimized current-desktop window strictly overflows past the bar's desktop-facing edge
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
    property TaskManager.TasksModel deskTasks: null
    property Component deskTasksComp: Component {
        TaskManager.TasksModel {
            id: dt
            property TaskManager.ActivityInfo activityInfo: TaskManager.ActivityInfo {}
            groupMode: TaskManager.TasksModel.GroupDisabled
            filterByScreen: false
            filterByCurrentVirtualDesktop: true
            filterByActivity: true
            activity: dt.activityInfo.currentActivity
            filterMinimized: true
            onDataChanged: (topLeft, bottomRight, roles) => { if (w.relevantDesk(roles)) Qt.callLater(w.scanDesk) }     // qmllint disable signal-handler-parameters
            onRowsInserted: Qt.callLater(w.scanDesk)
            onRowsRemoved: Qt.callLater(w.scanDesk)
            onModelReset: Qt.callLater(w.scanDesk)
        }
    }
    function watchMaximized() {
        if (deskTasks) return
        deskTasks = deskTasksComp.createObject(w)
        Qt.callLater(scanDesk)
    }
    function relevantDesk(r) {
        const R = TaskManager.AbstractTasksModel
        return !r || r.length === 0 || r.indexOf(R.IsMaximized) >= 0 || r.indexOf(R.ScreenGeometry) >= 0
            || r.indexOf(R.IsWindow) >= 0 || r.indexOf(R.Geometry) >= 0 || r.indexOf(R.SkipTaskbar) >= 0
            || r.indexOf(R.IsFullScreen) >= 0
    }
    function scanDesk() {
        if (!deskTasks) return
        const R = TaskManager.AbstractTasksModel
        const m = {}, has = {}, dr = []
        for (let i = 0; i < deskTasks.count; i++) {
            const idx = deskTasks.index(i, 0)
            if (deskTasks.data(idx, R.IsWindow) !== true) continue
            if (deskTasks.data(idx, R.SkipTaskbar) === true) continue
            const s = screenAt(deskTasks.data(idx, R.ScreenGeometry))
            if (s) {
                has[s.name] = true
                if (deskTasks.data(idx, R.IsMaximized) === true)
                    m[s.name] = true
            }
            if (deskTasks.data(idx, R.IsFullScreen) !== true) {
                const g = deskTasks.data(idx, R.Geometry)
                if (g && g.width > 0 && g.height > 0)
                    dr.push({ x: g.x, y: g.y, width: g.width, height: g.height, screen: s ? s.name : "" })
            }
        }
        if (JSON.stringify(m) !== JSON.stringify(maximized)) maximized = m
        if (JSON.stringify(has) !== JSON.stringify(hasWindow)) hasWindow = has
        if (JSON.stringify(dr) !== JSON.stringify(deskRects)) deskRects = dr
    }

    property TaskManager.TasksModel tasks: TaskManager.TasksModel {
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortLastActivated
        filterByScreen: false
        filterByVirtualDesktop: false
        filterByActivity: false
        filterHidden: false
        onDataChanged: (topLeft, bottomRight, roles) => { if (w.relevant(roles)) w.schedule() }     // qmllint disable signal-handler-parameters
        onRowsInserted: w.schedule()
        onRowsRemoved: w.schedule()
        onModelReset: w.schedule()
        onActiveTaskChanged: w.schedule()
    }
    readonly property var roles: {
        const R = TaskManager.AbstractTasksModel
        return [R.IsWindow, R.IsMinimized, R.IsActive, R.AppId, R.ScreenGeometry, R.Geometry, R.IsFullScreen, R.IsMaximized]
    }
    function relevant(r) { return !r || r.length === 0 || r.some(x => roles.indexOf(x) >= 0) }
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
        const seen = {}, fs = {}, rs = []
        let act = "", app = ""
        // most recent first: the first window met on a screen is the one on top there
        for (let i = 0; i < tasks.count; i++) {
            const idx = tasks.index(i, 0)
            if (tasks.data(idx, R.IsWindow) !== true || tasks.data(idx, R.IsMinimized) === true) continue
            const g = tasks.data(idx, R.Geometry)
            if (g && g.width > 0) rs.push({ x: g.x, y: g.y, width: g.width, height: g.height })
            const s = screenAt(tasks.data(idx, R.ScreenGeometry))
            if (!s) continue
            if (tasks.data(idx, R.IsActive) === true && !act) {
                act = s.name
                app = String(tasks.data(idx, R.AppId) || "").toLowerCase()
            }
            if (seen[s.name]) continue
            seen[s.name] = true
            fs[s.name] = tasks.data(idx, R.IsFullScreen) === true
                || (tasks.data(idx, R.IsMaximized) !== true && covers(tasks.data(idx, R.Geometry), s))
        }
        if (act !== activeScreen) activeScreen = act
        if (app !== activeApp) activeApp = app
        if (JSON.stringify(fs) !== JSON.stringify(fullscreen)) fullscreen = fs
        if (JSON.stringify(rs) !== JSON.stringify(rects)) rects = rs
    }
    Component.onCompleted: schedule()

    // ------------------------------------------------------------------ clearing the desk (the launcher)
    // The launcher presents itself on the bare desktop of ITS screen: the windows there are minimized
    // (KWin's magic lamp sends them into their Glimpse pins) and, when it closes or moves to another
    // screen, exactly those come back. The other screens keep their windows. KWin's own show-desktop
    // can't do this: it's for every screen, and it ends the moment the launcher takes the keyboard.
    property var cleared: ({})                  // screen name -> window ids minimized there, most recently used first
    // Who holds a screen cleared (the launcher, the power page: "owner"): its windows come back only when the
    // last one lets go, and a moment later, so one handing the screen to another (the launcher's power button
    // opens the power page, or restyling switches stages) doesn't bring them back in between.
    property var holders: ({})                  // screen name -> { owner: true }
    property var pending: ({})                  // screen name -> true: coming back once the handover grace is over
    property var fastPending: ({})              // screen name -> true: immediate next-turn restore (plain close / move)
    property var restoring: ({})                // screen name -> { ids, at }: recently unminimized (async re-sweep)
    function hold(scr, owner) {
        const h = Object.assign({}, holders); h[scr] = Object.assign({}, h[scr] || {}); h[scr][owner || "launcher"] = true; holders = h
        if (pending[scr]) { const p = Object.assign({}, pending); delete p[scr]; pending = p }
        if (fastPending[scr]) { const fp = Object.assign({}, fastPending); delete fp[scr]; fastPending = fp }
    }
    function idsAt(idx) {
        return Array.prototype.slice.call(tasks.data(idx, TaskManager.AbstractTasksModel.WinIdList) || []).map(String)
    }
    function clear(scr, owner) {
        hold(scr, owner)
        const R = TaskManager.AbstractTasksModel
        const out = []
        for (let i = 0; i < tasks.count; i++) {
            const idx = tasks.index(i, 0)
            if (tasks.data(idx, R.IsWindow) !== true || tasks.data(idx, R.IsMinimized) === true) continue
            if (tasks.data(idx, R.SkipTaskbar) === true) continue
            const s = screenAt(tasks.data(idx, R.ScreenGeometry))
            if (!s || s.name !== scr) continue
            const ids = idsAt(idx)
            if (!ids.length) continue
            out.push(ids[0])
            tasks.requestToggleMinimized(idx)
        }
        const next = Object.assign({}, cleared)
        next[scr] = (next[scr] || []).concat(out)
        cleared = next
        if (restoring[scr] && Date.now() - restoring[scr].at < 400) clearRecheck.restart()
        if (Shell.debug) console.warn("ATOM windows cleared", scr, out.length, "for", owner || "launcher")
    }
    function resweep() {
        const R = TaskManager.AbstractTasksModel
        const now = Date.now()
        let changed = false
        const nextCleared = Object.assign({}, cleared)
        const nextRestoring = Object.assign({}, restoring)
        for (const scr in nextRestoring) {
            const info = nextRestoring[scr]
            if (!info || now - info.at >= 400 || !holders[scr]) {
                delete nextRestoring[scr]
                continue
            }
            const out = []
            const already = new Set(nextCleared[scr] || [])
            for (let i = 0; i < tasks.count; i++) {
                const idx = tasks.index(i, 0)
                if (tasks.data(idx, R.IsWindow) !== true || tasks.data(idx, R.IsMinimized) === true) continue
                if (tasks.data(idx, R.SkipTaskbar) === true) continue
                const s = screenAt(tasks.data(idx, R.ScreenGeometry))
                if (!s || s.name !== scr) continue
                const ids = idsAt(idx)
                if (!ids.length || info.ids.indexOf(ids[0]) < 0) continue
                tasks.requestToggleMinimized(idx)
                if (!already.has(ids[0])) { out.push(ids[0]); already.add(ids[0]) }
            }
            if (out.length) {
                nextCleared[scr] = (nextCleared[scr] || []).concat(out)
                changed = true
                if (Shell.debug) console.warn("ATOM windows reswept", scr, out.length)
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
    property Timer graceTimer: Timer { interval: 140; onTriggered: { for (const scr in w.pending) w.bringBack(scr); w.pending = ({}) } }
    property Timer fastRestore: Timer { interval: 0; onTriggered: { for (const scr in w.fastPending) w.bringBack(scr); w.fastPending = ({}) } }
    property Timer clearRecheck: Timer { interval: 140; onTriggered: w.resweep() }
    function bringBack(scr) {
        const R = TaskManager.AbstractTasksModel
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
        let last = null
        for (const id of ids) {
            for (let i = 0; i < tasks.count; i++) {
                const idx = tasks.index(i, 0)
                if (tasks.data(idx, R.IsMinimized) !== true) continue
                if (idsAt(idx).indexOf(id) >= 0) { tasks.requestToggleMinimized(idx); last = idx; break }
            }
        }
        // the one used most recently gets the keyboard back (it had it before): a window brought back after
        // the shell's surface is gone isn't activated by KWin on its own. Not while the launcher, the power page or the
        // taskbar editor is still open elsewhere (it moved to another screen with the pointer), nor under Game Keeper's
        // game menu (the power page or the launcher opened from it hands back to it): it would take their keyboard
        if (last && !(Shell.kind in Shell.solo)) tasks.requestActivate(last)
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
        else tasks.requestActivate(idx)
        return true
    }

    // windows something else is bringing back (a click in Glimpse while the launcher is open): the
    // launcher's restore leaves them alone, so they come back once, on top
    function release(ids) {
        const drop = Array.prototype.slice.call(ids || []).map(String)
        if (!drop.length) return
        const next = {}
        for (const scr in cleared) next[scr] = cleared[scr].filter(id => drop.indexOf(id) < 0)
        cleared = next
    }
}
