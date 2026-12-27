import QtQuick
import Atom
import Rice
import AtomBar
import "../../AtomBar/model.js" as L
import "../../AtomBar/edit.js" as E

// What's on the taskbar of the screen looked at, read off the running bar (AtomBar), what waits out of sight, everything that could be
// on it, and the moves. A move shows on the bar itself at once (Bar.preview) and is kept by `atom bar arrange`, which has the way back.
Item {
    id: arr
    visible: false
    required property Choices c
    // the taskbar that's changed: the screen's own (its oldest: atom/barkeep.py), or its second one while that is picked
    readonly property var bars: (arr.c.shown.name ? Bars.onScreen(arr.c.shown.name) : []).sort((a, b) => a.applet.id - b.applet.id)
    readonly property Item bar: arr.bars.find(b => b.applet.id === arr.c.model.barPicked) || arr.bars[0] || null
    readonly property bool second: arr.bars.length > 1 && arr.bar !== arr.bars[0]
    readonly property var edges: arr.bars.map(b => b.edgeName)
    // the app drawer there: its edge ("": none is free), and where it is on that screen (null: it's hidden)
    readonly property string drawer: arr.c.get("taskbar.windows") === "bar" ? "" : Shell.drawerEdge(arr.c.shown.name || "", arr.c.get("strip.edge"))
    readonly property var drawerRect: {
        const r = Shell.island("strip", arr.c.shown.name || ""), s = Array.from(Qt.application.screens).find(x => x.name === arr.c.shown.name)
        return r && s ? { x: r.x - s.virtualX, y: r.y - s.virtualY, w: r.width, h: r.height } : null
    }
    readonly property bool every: arr.c.all && !arr.second     // the same on every screen's
    // each by the edge it's on: [{ id, name }]
    readonly property var named: {
        const seen = {}
        return arr.bars.map(b => { const e = b.edgeName[0].toUpperCase() + b.edgeName.slice(1), n = seen[e] = (seen[e] || 0) + 1; return { id: b.applet.id, name: n > 1 ? e + " " + n : e } })
    }
    // the one that isn't changed now, to press in the picture: { id, name, x, y, w, h } round its islands
    readonly property var others: arr.bars.filter(b => b !== arr.bar).map(b => {
        const l = Object.keys(b.islandInfo).map(i => b.islandInfo[i]).filter(i => i && i.w > 0 && i.h > 0)
        if (!l.length) return null
        const x = Math.min(...l.map(i => i.x)), y = Math.min(...l.map(i => i.y))
        return { id: b.applet.id, name: arr.named.find(n => n.id === b.applet.id).name + " taskbar", x: b.origin.x + x, y: b.origin.y + y, w: Math.max(...l.map(i => i.x + i.w)) - x, h: Math.max(...l.map(i => i.y + i.h)) - y }
    }).filter(r => r)
    readonly property bool horizontal: !arr.bar || arr.bar.horizontal
    readonly property var layout: arr.bar ? arr.bar.model : L.empty()

    // ---- everything there could be: `rice.py bar catalog` ([{ id, name, description, icon, symbol, group, module, enabled }]) ----
    property var catalog: []
    property var layouts: []
    property var sizes: ({})                    // { screen: { now, normal } }: how thick one is there by itself
    readonly property real usualThickness: (arr.sizes[arr.c.shown.name || ""] || {}).normal || 0
    function ask() { sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" bar catalog --json #catalog') }
    RiceShell {
        id: sh
        onNewData: (source, data) => {
            try { const all = JSON.parse(String(data["stdout"] || "{}")); arr.catalog = all.widgets || []; arr.layouts = all.layouts || []; arr.sizes = all.sizes || {} } catch (e) { console.warn("Atom customize: no widgets:", e) }
            disconnectSource(source)
        }
    }

    // ---- what's there ----
    function nameIn(a) { const which = a.pluginName === "com.viviatech.button" ? String(a.configuration.button || "") : ""; return a.pluginName + (which ? "#" + which : "") }
    // each widget of the bar by its id: { id, plugin: as the catalog has it, name, line, icon, symbol, shows, own: it has settings of KDE's kind }
    readonly property var things: {
        const b = arr.bar, out = {}
        if (!b) return out
        void b.slotsRev
        for (const a of Array.from(b.applet.applets)) {
            const plugin = arr.nameIn(a), w = arr.catalog.find(x => x.id === plugin), s = b.slots[a.id]
            out[a.id] = { id: a.id, applet: a, plugin: plugin, known: !!w || !arr.catalog.length, name: w ? w.name : String(a.title || plugin), line: w ? w.description : "", icon: w ? w.icon : String(a.icon || ""),
                          symbol: w ? w.symbol || "" : "", group: w ? w.group : "", module: w ? w.module : "", shows: !!s && s.shown, own: a.hasConfigurationInterface && !(w && w.group !== "kde") }
        }
        return out
    }
    readonly property var names: { const out = {}; for (const id in arr.things) out[id] = arr.things[id].name; return out }
    // [{ id, zone, name, props, items: [a thing] }], along the bar
    readonly property var islands: {
        const out = []
        for (const z of L.ZONES) for (const i of arr.layout.zones[z])
            out.push({ id: i.id, zone: z, name: E.islandName(i, arr.names), props: i.props || {}, items: i.items.map(a => arr.things[a]).filter(x => x) })
        return out
    }
    readonly property var away: arr.layout.stash.map(a => arr.things[a]).filter(x => x && x.known)
    readonly property var more: { const have = Object.keys(arr.things).map(id => arr.things[id].plugin); return arr.catalog.filter(w => have.indexOf(w.id) < 0) }
    function island(id) { return arr.islands.find(i => i.id === id) || null }
    function islandOf(id) { return arr.islands.find(i => i.items.some(w => w.id === Number(id))) || null }
    // where its settings are: a widget alone on its island shares the island's sheet
    function path(id) { const i = arr.islandOf(id); return !i ? ["taskbar"] : i.items.length > 1 ? ["taskbar", i.id, String(id)] : ["taskbar", i.id] }
    // the arrangement it's in now, of those there are for its style ("": one of your own)
    readonly property var ways: { const s = arr.c.get("bar.style"); return arr.layouts.filter(a => !a.style || a.style === s) }
    readonly property string way: E.arrangementOf(arr.layout, arr.ways, a => (arr.things[a] || {}).plugin || "")

    // ---- where things are on the screen ({ x, y, w, h }), as they glide ----
    readonly property var window: { const b = arr.bar; return b && b.win ? { x: b.origin.x - b.scenePos.x, y: b.origin.y - b.scenePos.y, w: b.win.width, h: b.win.height } : { x: -1e6, y: 0, w: 0, h: 0 } }
    function rectOf(id) {
        const b = arr.bar, s = b ? b.slots[id] : null
        return s && s.visible ? { x: b.origin.x + s.x, y: b.origin.y + s.y, w: s.width, h: s.height } : null
    }
    function islandRect(id) {
        const b = arr.bar, i = b ? b.islandInfo[id] : null
        return i ? { x: b.origin.x + i.x, y: b.origin.y + i.y, w: i.w, h: i.h } : null
    }

    // ---- moving ----
    property var from: null                     // the layout before what's in hand was lifted
    function lift() { arr.from = L.clone(arr.layout) }
    function show(l) { if (arr.bar) arr.bar.preview(l) }
    function back() { if (arr.from) arr.show(arr.from); arr.from = null }
    // the layout `l` for good. `words`: what it did ("Clock moved")
    function keep(l, words) {
        const b = arr.bar, was = arr.from || arr.layout
        arr.from = null
        if (!b) return
        arr.show(l)
        if (L.stringify(l) === L.stringify(was)) return
        arr.c.model.run("arrange", arr.c.model.riceCmd(["bar", "arrange", "--bar", String(b.applet.id)].concat(arr.every ? ["--too"] : [], ["--as", words, L.stringify(l)])))
    }
    Connections { target: arr.c.model; function onStatusChanged() { if (arr.c.model.status && arr.bar) arr.bar.configChanged() } }        // (it didn't go: the bar as it's written)
    // a new widget at `place` (edit.js; none: an island of its own in the middle)
    function add(plugin, place) {
        const at = !place ? [] : place.kind === "into" ? ["--island", arr.layout.zones[place.zone][place.island].id + ":" + place.index] : ["--zone", place.zone + ":" + place.index]
        arr.c.model.run("barwidget", arr.c.model.riceCmd(["bar", "add"].concat(arr.every ? [] : ["--bar", String(arr.bar.applet.id)], at, [plugin])))
    }
    function putBack(id) { arr.keep(E.putItem(arr.layout, id, { zone: "center", kind: "new", index: -1 }), arr.names[id] + " is back on the taskbar") }
    function putAway(ids) { arr.keep(ids.reduce((l, a) => L.insert(l, a, { stash: true }), arr.layout), (ids.length === 1 ? arr.names[ids[0]] : ids.length + " widgets") + " put away") }
    // `other` where widget `id` is, which is put away: one that waits (its id) or a new one (a plugin)
    function swap(id, other) {
        if (typeof other !== "number") return arr.c.model.run("barwidget", arr.c.model.riceCmd(["bar", "add", "--bar", String(arr.bar.applet.id), "--instead", String(id), other]))
        const l = L.clone(arr.layout)
        for (const z of L.ZONES) for (const i of l.zones[z]) i.items = i.items.map(a => a === id ? other : a)
        l.stash = l.stash.filter(a => a !== other).concat([id])
        arr.keep(l, arr.names[other] + " in the place of " + arr.names[id])
    }
    function split(id) { arr.keep(E.splitItem(arr.layout, id), arr.names[id] + " has its own island") }
    function step(id, by) { arr.keep(E.putItem(arr.layout, id, E.stepItem(arr.layout, id, E.itemPlace(arr.layout, id), by)), arr.names[id] + " moved") }
    function stepIsland(id, by) { arr.keep(E.putIsland(arr.layout, id, E.stepIsland(arr.layout, id, E.islandPlace(arr.layout, id), by)), arr.island(id).name + " moved") }
    function zone(id, z) { arr.keep(E.putIsland(arr.layout, id, { zone: z, index: arr.layout.zones[z].length }), arr.island(id).name + " moved") }
    function props(id, p) { arr.keep(L.setIslandProps(arr.layout, id, p), arr.island(id).name + "'s new look") }
    function remove(id) { arr.c.model.run("barwidget", arr.c.model.riceCmd(["bar", "remove", String(id)])) }
    function arrange(way) { arr.c.model.run("arrange", arr.c.model.riceCmd(["bar", "layout"].concat(arr.every ? ["--bar", "all"] : ["--bar", String(arr.bar.applet.id)], [way]))) }
}
