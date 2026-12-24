import QtQuick
import Atom
import Rice

// What a search finds, as one list for every launcher style: KRunner's matches (the launcher's runner: apps, settings,
// files, maths, units...) by kind, Atom's own places among them (the clipboard, the calendar, the Theme page...), and
// "Search the web" always last, once. That row is KDE's own web search when it has one for the text (so the engine picked
// in KDE's settings counts), DuckDuckGo until then; a shortcut such as "gh: atom" keeps its own row.
// An entry: { key, name, desc, kind, icon | glyph, model, row, roles } (KRunner's), { …, place } or { …, web }.
// The launcher opens them (openFound). Nothing here is look: each style draws the list its own way.
Item {
    id: sl
    required property var launcher      // main.qml: query, runnerModel, runnerIds, searching
    property bool active: false         // the launcher shows
    visible: false
    property var results: []
    readonly property var runner: launcher.runnerModel
    readonly property string query: launcher.query.trim()
    readonly property int most: 39

    // ------------------------------------------------------------------ Atom's own places
    // (words: what else people call it. A place shows once two letters are typed that begin one of its words)
    readonly property var places: [
        { place: "clipboard", name: "Clipboard", glyph: "content_paste", desc: "What you copied lately", words: "copy paste history" },
        { place: "control", name: "Control Center", glyph: "tune", desc: "Sound, networks, Bluetooth and quick switches", words: "quick settings volume brightness" },
        { place: "calendar", name: "Calendar", glyph: "calendar_month", desc: "The month and what's coming up", words: "date agenda events" },
        { place: "apps", name: "Notifications", glyph: "notifications", desc: "What your apps told you", words: "alerts messages history", portal: true },
        { place: "stats", name: "System", glyph: "monitoring", desc: "Processor, memory, graphics and temperatures", words: "cpu gpu ram memory performance temperature usage", portal: true },
        { place: "gamekeeper", name: "Game Keeper", glyph: "sports_esports", desc: "Your games' tuning and what it found", words: "games tuning proton steam", module: true },
        { place: "theme", name: "Theme", glyph: "palette", desc: "Wallpapers, colours, saved looks and the desk's clocks", words: "wallpapers colours colors looks appearance customize personalize" },
        { place: "look:taskbar", name: "Taskbar look", glyph: "dock_to_bottom", desc: "Its style, corners, spacing and size, tried on it", words: "style islands corners size appearance" },
        { place: "bareditor", name: "Edit the taskbar", glyph: "dashboard_customize", desc: "What's on it and where: add, move, remove", words: "taskbar widgets panel bar customize pins" },
        { place: "look:material", name: "Materials", glyph: "texture", desc: "What the taskbar, panels and windows are made of, tried on them", words: "glass blur liquid transparent satin aurora" },
        { place: "look:strip", name: "Top strip", glyph: "toolbar", desc: "The strip at the top of the screens: its look, size and what's in it", words: "glimpse windows pills top bar" },
        { place: "manager", name: "Atom Manager", glyph: "deployed_code", desc: "Updates and health", words: "updates health version credits about" },
        { place: "welcome", name: "First steps", glyph: "flag", desc: "A few things to try, and Atom's keys", words: "welcome help tour start guide tips" },
        { place: "power", name: "Power", glyph: "power_settings_new", desc: "Lock, sleep, restart or shut down", words: "lock sleep suspend restart reboot shutdown log out" },
    ]
    function placesFor(low) {
        if (low.length < 2) return []
        const scr = Shell.screen
        return places.filter(p => {
            if (p.portal && !Shell.portals[scr + "/" + p.place]) return false          // (its widget isn't on this screen's bar)
            if (p.module && !Prefs.moduleEnabled("gamekeeper", Prefs.moduleEnabled("gamepad", true))) return false
            const name = p.name.toLowerCase()
            return name.startsWith(low) || (name + " " + p.words).split(" ").some(w => w.startsWith(low))
        }).map(p => ({ key: "atom/" + p.place, name: p.name, desc: p.desc, kind: "Atom", glyph: p.glyph, place: p.place }))
    }

    // ------------------------------------------------------------------ KRunner's matches
    // (read by role name through delegates: the roles' numbers are Kicker's private enum)
    Instantiator {
        id: groups
        model: sl.active ? sl.runner : null
        delegate: Instantiator {
            id: group
            required property int index
            readonly property string kindName: model ? String(model.name || "") : ""
            model: sl.runner ? sl.runner.modelForRow(index) : null
            delegate: QtObject {
                required property int index
                required property var model
            }
            onObjectAdded: settle.restart()
            onObjectRemoved: settle.restart()
        }
        onObjectAdded: settle.restart()
        onObjectRemoved: settle.restart()
    }
    Connections { target: sl.runner; enabled: sl.active && !!sl.runner; function onQueryFinished() { settle.restart() } }
    onQueryChanged: { if (query) settle.restart(); else sl.collect() }
    onActiveChanged: { if (active) settle.restart(); else { settle.stop(); results = [] } }
    Timer { id: settle; interval: 40; onTriggered: if (sl.active) sl.collect() }

    function collect() {
        const q = sl.query, low = q.toLowerCase()
        if (!q) { if (results.length) results = []; return }
        const apps = [], rest = []
        let web = null
        for (let g = 0; g < groups.count; g++) {
            const h = groups.objectAt(g)
            if (!h) continue
            const id = sl.launcher.runnerIds[g], into = id === "krunner_services" ? apps : rest
            for (let i = 0; i < h.count; i++) {
                const r = h.objectAt(i), name = r ? String(r.model.display || "") : ""
                if (!name) continue
                const it = { key: id + "/" + name, name: name, desc: String(r.model.description || ""), kind: h.kindName, icon: r.model.decoration,
                             model: h.model, row: i, roles: r.model }
                if (id === "krunner_webshortcuts") {
                    it.kind = "Web"
                    if (name.toLowerCase().includes(low)) { web = web || it; continue }      // the whole text on the usual engine: the last row
                }
                into.push(it)
            }
        }
        // an app called what's typed comes before Atom's places, they before the rest
        const mine = sl.placesFor(low)
        const named = apps.some(a => a.name.toLowerCase().startsWith(low)) || !mine.some(p => p.name.toLowerCase().startsWith(low))
        const out = (named ? apps.concat(mine) : mine.concat(apps)).concat(rest).slice(0, sl.most)
        // still looking, nothing yet: what was there stays a moment longer (no flash of the web row alone at every letter)
        if (!out.length && sl.launcher.searching && results.length) return
        out.push({ key: "web", name: "Search the web", icon: "internet-web-browser", kind: "Web", web: true,
                   desc: web ? web.name : "“" + q + "” on DuckDuckGo", model: web ? web.model : null, row: web ? web.row : -1 })
        results = out
        if (Shell.debug) console.warn("ATOM found", JSON.stringify(q), out.length, JSON.stringify(out.map(r => r.kind + ": " + r.name)))
    }
}
