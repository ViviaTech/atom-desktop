import QtQuick
import Atom
import Rice
import "walls.js" as Walls

// What there is on this desktop, for the places to read (places/*.js): its screens, widgets, panels, add-ons, looks, keyboards, with every
// setting of them (Choices). It asks for nothing until the page is open.
Choices {
    id: h
    property RicePalette pal                    // of the screen looked at
    readonly property bool many: h.screens.length > 1
    readonly property int gpus: h.model.gpuCount
    readonly property string system: Os.name
    property bool pictured: true                // the picture is of the screen looked at: what there is to add waits under it

    // ---- the things add-ons bring ----
    function things(kind) { return Prefs.things(kind) }
    function thing(kind, key) { return Things.all(kind).find(t => t.key === key) || null }
    function nameOf(kind, key) { const t = h.thing(kind, key); return t ? t.name : "" }
    function module(id) { return Things.addon(id) }

    // ---- materials ----
    readonly property var surfaces: ["taskbar", "launcher", "panels", "windows", "keyboard"]
    readonly property var ownKeys: Prefs.ownKeys
    readonly property real tintAmount: Prefs.tintAmount
    function material(id) { return h.thing("material", id) }
    function addsOf(area) { return Prefs.addsOf[area] || [] }
    function glass(area) { const d = Prefs[area.startsWith("taskbar") ? "controlGlass" : "cardGlass"]; return d[h.pal && h.pal.light ? "light" : "dark"] }
    function seesThrough(id) { return Prefs.materialSeeThrough(id) }
    function blurs(id) { return Prefs.materialBlurs(id) }
    function touched(area) { return h.addsOf(area).some(k => k !== "material" && !h.usual(area + "." + k)) }
    // When "Keep text readable" adds 0 shade on the free taskbar (over this screen's wallpaper, or over a window under
    // the bar when overflowing), explain why toggling it does nothing here.
    function readableIdle(area, mat) {
        if (area !== "taskbar" || !h.pal || !Prefs.materialSeeThrough(mat)) return null
        const bar = h.arrangement.bar
        const edge = (bar && bar.edgeName) || h.get("bar.window.location") || "bottom"
        const s = (h.pal.values && h.pal.values._barStrip && h.pal.values._barStrip[edge])
            || ({ busy: 0.25, lum: h.pal.light ? 0.75 : 0.12, spread: 0.08 })
        const under = !!(bar && bar.overflowing)
        const behind = under ? (h.pal.light ? "#000000" : "#ffffff") : Prefs.behindStrip(s, h.pal)
        if (behind === undefined) return null
        const tint = h.get("taskbar.tint"), amount = h.get("taskbar.amount")
        let bg = C.rgb(behind)
        if (mat === "liquid") {
            const own = h.glass("taskbar")
            bg = C.mix(bg, C.rgb(tint ? Prefs.tintColor(tint, h.pal) : own.color), Prefs.amount(amount, own.amount))
        } else if (tint) {
            bg = C.mix(bg, C.rgb(Prefs.tintColor(tint, h.pal)), Prefs.amount(amount, h.tintAmount))
        }
        if (Prefs.readable(h.pal, bg) > 0.001) return null
        const wall = !under && Prefs.readable(h.pal, behind) <= 0.001
        return wall
            ? { note: "Text already reads on this wallpaper.", line: "Just enough shade behind the words. Text already reads on this wallpaper, so this has nothing to add here." }
            : { note: "Text already reads on this colour.", line: "Just enough shade behind the words. Text already reads on this colour, so this has nothing to add here." }
    }

    // ---- the desktop's widgets ([{ id, name, thing, sum }]; a second clock is "clock-2") ----
    readonly property var widgets: (h.get("desk.widgets") || []).map(id => {
        const m = /^(.+)-(\d+)$/.exec(id), t = h.thing("widget", m ? m[1] : id)
        if (!t) return null
        const lead = (t.options || []).find(o => o.kind === "choice" && ["back", "depth"].indexOf(o.id) < 0)
        return { id: id, thing: t, name: t.name + (m ? " " + m[2] : ""), sum: lead ? (h.answers(lead).find(a => a[0] === h.get("desk." + id + "." + lead.id)) || ["", ""])[1] : "" }
    }).filter(w => w)
    // KDE's own there, and what there is of them ("kde-<its number>" on the page): [{ id, num, plugin, name, line, icon, applet, box: with its frame, rim: how much of it that is }]
    readonly property var kdeThere: (Shell.beside[h.shown.name || ""] || []).map(w => {
        const e = h.kdeCould.find(x => x.id === w.plugin) || { name: w.name, description: "", icon: w.icon }
        return { id: "kde-" + w.id, num: w.id, plugin: w.plugin, name: e.name, line: e.description || "", icon: e.icon || w.icon, applet: w.applet, rim: w.rim, box: { x: w.x, y: w.y, w: w.w, h: w.h } }
    })
    readonly property var kdeCould: h.arrangement.catalog.filter(w => w.group === "kde").sort((a, b) => (a.bars ? 1 : 0) - (b.bars ? 1 : 0) || a.name.localeCompare(b.name))
    // the one called `id` there, Atom's or KDE's: { id, name, symbol, icon }
    function onDesk(id) {
        const w = h.widgets.find(x => x.id === id), k = w ? null : h.kdeThere.find(x => x.id === id)
        return w ? { id: id, name: w.name, symbol: w.thing.icon || "widgets", icon: "" } : k ? { id: id, name: k.name, symbol: "", icon: k.icon } : null
    }
    // where they stand on the screen looked at (the desk applet's own file: atom/desk/show.py)
    WatchedJson { id: stands; path: h.shown.name ? h.home + "/.local/state/rice/desktop-" + h.shown.name + ".json" : "" }
    readonly property var stand: stands.value
    readonly property var pieces: (h.stand && h.stand.apart) || []                    // its picture in pieces, far to near: [{ url, t }]
    WatchedJson { id: sky; path: h.home + "/.cache/rice/weather.json" }
    readonly property var weather: sky.value
    // the depth effect can be asked about this picture: what it sees with is on this computer
    readonly property bool sees: (!!h.depth && h.depth.installed) || !!h.depthNow && ["ready", "working"].indexOf(h.depthNow.state) >= 0

    // ---- panels ----
    readonly property var panels: Prefs.things("panel").filter(p => !p.inner)
    function keysOf(p) { return Hotkeys.text(p.key) }
    function canOpenPanel(p) { return !!(p && (p.file || Shell.screenFor(p.key, h.shown.name))) }

    // ---- add-ons ----
    readonly property var modules: (h.model.page && h.model.page.modules) || []
    readonly property var kinds: (h.model.page && h.model.page.kinds) || ({})         // { kind: { name, icon, own } }: what one can bring
    function moduleOn(id) { return Prefs.moduleEnabled(id) }

    // ---- the picture and its colours ----
    readonly property string wallName: { const w = h.walls.find(x => x.path === h.shown.image); return w ? w.name : String(h.shown.image || "").split("/").pop().replace(/\.[^.]+$/, "") }
    readonly property string moodNow: { const m = h.get("colours.mood"); return m !== "auto" && m ? m : h.pal ? h.pal.mood : "soft" }
    readonly property string moodName: h.moodNow ? h.moodNow[0].toUpperCase() + h.moodNow.slice(1) : ""
    readonly property bool ownAccents: ["primary", "secondary", "tertiary"].some(r => h.get("colours." + r))
    function accent(role) { return (h.shown.colours || {})[role] || (h.pal ? h.pal[role] : "#8080ff") }

    readonly property int waiting: (h.model.page && h.model.page.waiting) || 0        // videos among them that can't be shown yet
    // your pictures ([{ id: its path, name, thumb, moves, mood, accent }])
    WatchedJson { id: read; path: h.home + "/.cache/rice/walls-index.json" }
    readonly property var walls: Walls.sorted(h.model.page, read.value).map(w => Object.assign(w, { id: w.path, line: w.name + "." }))

    // pictures from elsewhere (wallhaven)
    readonly property Online online: Online { c: h }

    // ---- the depth effect: what it still has to fetch ({ modelMB, runtimeMB, installed }), and what its one job is doing (bin/depth.py) ----
    readonly property var depth: (h.model.page && h.model.page.depth) || null
    readonly property bool depthOn: Prefs.moduleEnabled("depth")
    WatchedJson { id: depthJob; path: h.home + "/.cache/rice/depth/status.json" }
    readonly property var depthNow: depthJob.value

    // ---- looks ----
    readonly property var looks: (h.model.page && h.model.page.presets) || []
    readonly property var ready: h.model.ready

    // ---- every font and every icon there is, once somebody looks for one ----
    property var fonts: []
    readonly property var monos: h.model.more.monos || []
    function newFont() { h.fonts = []; h.askFonts() }
    property var icons: []
    function askFonts() { if (!h.fonts.length) h.fonts = Qt.fontFamilies().filter((f, i, all) => f && f[0] !== "." && all.indexOf(f) === i).sort((a, b) => a.localeCompare(b)) }
    function askIcons() { if (!h.icons.length) sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" icons --names #names') }

    // ---- icons, the lock screen, keyboards: asked for when the page opens ----
    property var iconThemes: []
    readonly property string iconName: (h.iconThemes.find(t => t.id === h.get("icons.set")) || {}).name || h.get("icons.set")
    readonly property string lockName: h.get("lock.face") === "plasma" ? "Plasma's own" : h.nameOf("face", h.get("lock.face"))
    property var lit: null                      // rgb.py status
    readonly property var keyboards: ((h.lit && h.lit.devices) || []).filter(d => d.connected || d.ready)
    WatchedJson { id: clockLast; path: h.model.page && h.model.page.clock ? h.model.page.clock.last : "" }
    WatchedJson { id: lockLast; path: h.model.page && h.model.page.lock ? h.model.page.lock.last : "" }
    // what a face is drawn with on the screen looked at (the lock screen's, before it ever wore one of Atom's: as on the desktop)
    function given(lock) {
        for (const f of lock ? [lockLast, clockLast] : [clockLast]) { const s = (f.value || {}).screens || {}, g = s[h.shown.name] || s[h.shown.id]; if (g) return g }
        return null
    }

    // ---- the pointers, KDE's global themes, and whether the login screen and the computer's start look like Atom ----
    readonly property var pointers: h.model.more.pointers || []
    readonly property var pointer: h.pointers.find(p => p.id === h.get("pointer.theme")) || null
    readonly property var kdeLooks: h.model.more.kde || []
    readonly property var greets: h.model.more.greets || ({ login: false, start: false, can: {} })

    // ---- the screens ----
    readonly property var leading: h.screens.find(s => s.lead) || h.screens.find(s => s.main) || {}
    readonly property string leadName: h.leading.label || ""
    readonly property string overlap: ((h.model.page && h.model.page.arrangement) || {}).problem || ""

    // ---- what was changed ----
    readonly property var steps: h.model.steps

    // ---- KDE's own panels on the screen looked at ([{ bar: its id, on }]) ----
    readonly property var kdePanels: (h.model.barInfo.kde || []).filter(k => k.on === h.shown.name)

    RiceShell {
        id: sh
        onNewData: (source, data) => {
            const out = String(data["stdout"] || "")
            try {
                if (source.endsWith("#names")) h.icons = out.trim().split("\n")
                else if (source.endsWith("#icons")) h.iconThemes = JSON.parse(out).themes
                else if (out) h.lit = JSON.parse(out)
            } catch (e) { }
            disconnectSource(source)
        }
    }
    function ask() {
        h.model.openedAt = Date.now() / 1000
        h.model.reload()
        h.model.reloadMore()
        h.arrangement.ask()
        sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" icons --json #icons')
        sh.connectSource('python3 "$HOME/.config/plasma-rice/bin/rgb.py" status #lights')
    }
}
