.pragma library
// The Atom Bar's structure (docs/taskbar/README.md 4.2): zones -> islands -> items, plus the stash.
//   {"version": 1,
//    "zones": {"start": [island...], "center": [island...], "end": [island...]},
//    "stash": [appletId...]}
//   island = {"id": "launcher", "items": [appletId...], "props": {...}}
// Items are Plasma applet ids (every item on a bar is a widget). Island props are open: styles read what they
// know and keep the rest. The bar itself reads `role` ("jewel": the launcher's island) and `pad` (px inside the
// island before its first widget and after its last, over the style's). Applets in the stash are on the bar but shown nowhere (a disabled module's widget, the
// shell host). Every function here is pure: it returns a new layout and never changes the one it was given.
// Tested by tests/qml/tst_atombar_model.qml (tests/test_atombar.py).

var VERSION = 1
var ZONES = ["start", "center", "end"]

function empty() {
    return { version: VERSION, zones: { start: [], center: [], end: [] }, stash: [] }
}

function clone(l) {
    return JSON.parse(JSON.stringify(l))
}

function _id(v) {
    const n = Number(v)
    return Number.isInteger(n) && n > 0 ? n : 0
}

// A layout from anything (a parsed JSON value, maybe old or hand-edited): the right shape, every applet once
// (its first place wins), no empty islands, unique island ids. Unknown keys of islands and props are kept.
function normalize(raw) {
    const out = empty()
    if (!raw || typeof raw !== "object")
        return out
    const seen = {}
    const ids = {}
    const zones = raw.zones && typeof raw.zones === "object" ? raw.zones : {}
    for (const z of ZONES) {
        const list = Array.isArray(zones[z]) ? zones[z] : []
        for (const isl of list) {
            if (!isl || typeof isl !== "object")
                continue
            const items = []
            for (const v of (Array.isArray(isl.items) ? isl.items : [])) {
                const a = _id(v)
                if (a && !seen[a]) { seen[a] = true; items.push(a) }
            }
            if (!items.length)
                continue
            const copy = clone(isl)
            copy.items = items
            copy.props = copy.props && typeof copy.props === "object" && !Array.isArray(copy.props) ? copy.props : {}
            let id = typeof copy.id === "string" && copy.id ? copy.id : ""
            if (!id || ids[id])
                id = ""
            copy.id = id
            if (id) ids[id] = true
            out.zones[z].push(copy)
        }
    }
    for (const v of (Array.isArray(raw.stash) ? raw.stash : [])) {
        const a = _id(v)
        if (a && !seen[a]) { seen[a] = true; out.stash.push(a) }
    }
    // islands that came without an id (or with a taken one) get a fresh one
    for (const z of ZONES)
        for (const isl of out.zones[z])
            if (!isl.id) { isl.id = newIslandId(out); }
    return out
}

function parse(text) {
    if (!text)
        return null
    try {
        const raw = JSON.parse(String(text))
        if (!raw || typeof raw !== "object" || !raw.zones)
            return null
        return normalize(raw)
    } catch (e) {
        return null
    }
}

function stringify(l) {
    return JSON.stringify(l)
}

function islands(l) {
    const out = []
    for (const z of ZONES)
        for (const isl of l.zones[z])
            out.push(isl)
    return out
}

// every applet id in bar order (start, center, end), then the stash: KDE's AppletOrder
function flat(l) {
    const out = []
    for (const isl of islands(l))
        for (const a of isl.items)
            out.push(a)
    for (const a of l.stash)
        out.push(a)
    return out
}

function newIslandId(l) {
    const taken = {}
    for (const z of ZONES)
        for (const isl of l.zones[z])
            if (isl.id) taken[isl.id] = true
    let n = 1
    while (taken["i" + n])
        n++
    return "i" + n
}

// where an applet is: {zone, island (index in its zone), index (in the island)}, {stash: true, index}, or null
function locate(l, applet) {
    const a = _id(applet)
    for (const z of ZONES) {
        const list = l.zones[z]
        for (let i = 0; i < list.length; i++) {
            const k = list[i].items.indexOf(a)
            if (k >= 0)
                return { zone: z, island: i, index: k }
        }
    }
    const s = l.stash.indexOf(a)
    return s >= 0 ? { stash: true, index: s } : null
}

function remove(l, applet) {
    const a = _id(applet)
    const out = clone(l)
    for (const z of ZONES) {
        for (const isl of out.zones[z])
            isl.items = isl.items.filter(x => x !== a)
        out.zones[z] = out.zones[z].filter(isl => isl.items.length > 0)
    }
    out.stash = out.stash.filter(x => x !== a)
    return out
}

// Puts an applet at `at` (it leaves wherever it was first):
//   {zone, island, index}          into that island (index clamped; omitted = its end)
//   {zone, newIsland: i, props?}   a new island at position i of the zone (omitted / -1 = the zone's end)
//   {stash: true}                  the stash
//   nothing                        a new island at the end of the start zone
function insert(l, applet, at) {
    const a = _id(applet)
    if (!a)
        return clone(l)
    // (the place is read on the layout as it was: removing the applet may close its island and shift the rest)
    const before = locate(l, a)
    at = at || {}
    // the only applet of an island, put back into that island or right where it stands: nothing moves (and the
    // island keeps its id and props)
    if (before && !before.stash && before.zone === at.zone && l.zones[at.zone][before.island].items.length === 1
            && ((at.newIsland === undefined && at.island === before.island)
                || at.newIsland === before.island || at.newIsland === before.island + 1))
        return clone(l)
    const out = remove(l, a)
    if (at.stash) {
        out.stash.push(a)
        return out
    }
    const zone = ZONES.indexOf(at.zone) >= 0 ? at.zone : "start"
    const list = out.zones[zone]
    if (at.newIsland === undefined && at.island !== undefined) {
        let i = at.island
        let k = at.index === undefined ? -1 : at.index
        if (before && !before.stash && before.zone === zone) {
            const old = l.zones[zone][before.island]
            if (old.items.length === 1 && before.island < i)
                i--                                    // its island closed: the ones after moved down
            else if (before.island === i && k > before.index)
                k--                                    // same island, later place: it left a hole before it
        }
        if (i >= 0 && i < list.length) {
            const items = list[i].items
            items.splice(k < 0 || k > items.length ? items.length : k, 0, a)
            return out
        }
    }
    let n = at.newIsland === undefined ? -1 : at.newIsland
    if (n >= 0 && before && !before.stash && before.zone === zone && l.zones[zone][before.island].items.length === 1
            && before.island < n)
        n--
    const isl = { id: newIslandId(out), items: [a], props: at.props ? clone(at.props) : {} }
    list.splice(n < 0 || n > list.length ? list.length : n, 0, isl)
    return out
}

// Applets the bar has but the layout doesn't know go into a new island at the end of the start zone (in the
// order given); ids the bar no longer has leave. Returns {layout, changed}.
function reconcile(l, appletIds) {
    const have = {}
    for (const v of appletIds)
        have[_id(v)] = true
    let out = clone(l)
    let changed = false
    for (const a of flat(l))
        if (!have[a]) { out = remove(out, a); changed = true }
    const fresh = []
    for (const v of appletIds) {
        const a = _id(v)
        if (a && !locate(out, a) && fresh.indexOf(a) < 0)
            fresh.push(a)
    }
    if (fresh.length) {
        out.zones.start.push({ id: newIslandId(out), items: fresh, props: {} })
        changed = true
    }
    return { layout: out, changed: changed }
}

// KDE's AppletOrder only (a bar from before the Atom container, or a lost Layout): one island, in that order
function fromOrder(order, appletIds) {
    const l = empty()
    const known = {}
    for (const v of appletIds)
        known[_id(v)] = true
    const items = []
    for (const v of (order || [])) {
        const a = _id(v)
        if (a && known[a] && items.indexOf(a) < 0)
            items.push(a)
    }
    if (items.length)
        l.zones.start.push({ id: "i1", items: items, props: {} })
    return reconcile(l, appletIds).layout
}

// Plasma scripting's reorderApplets(order): each island keeps its applets, sorted by the order; islands of a zone
// sorted by their first applet's rank. Ids the order doesn't name keep their place after the named ones.
function reorder(l, order) {
    const rank = {}
    ;(order || []).forEach((v, i) => { const a = _id(v); if (a && rank[a] === undefined) rank[a] = i })
    const r = a => rank[a] === undefined ? Infinity : rank[a]
    const out = clone(l)
    for (const z of ZONES) {
        for (const isl of out.zones[z]) {
            const pos = {}
            isl.items.forEach((a, i) => pos[a] = i)
            isl.items.sort((x, y) => (r(x) - r(y)) || (pos[x] - pos[y]))
        }
        const ipos = {}
        out.zones[z].forEach((isl, i) => ipos[isl.id] = i)
        const first = isl => Math.min.apply(null, isl.items.map(r))
        out.zones[z].sort((p, q) => (first(p) - first(q)) || (ipos[p.id] - ipos[q.id]))
    }
    return out
}

// Moves a whole island (its applets and props) to position `index` of `zone` (omitted / -1 = the zone's end).
function moveIsland(l, islandId, zone, index) {
    if (ZONES.indexOf(zone) < 0)
        return clone(l)
    const out = clone(l)
    let isl = null
    for (const z of ZONES) {
        const i = out.zones[z].findIndex(x => x.id === islandId)
        if (i >= 0) {
            isl = out.zones[z][i]
            out.zones[z].splice(i, 1)
            if (z === zone && index > i)
                index--
            break
        }
    }
    if (!isl)
        return clone(l)
    const list = out.zones[zone]
    list.splice(index === undefined || index < 0 || index > list.length ? list.length : index, 0, isl)
    return out
}

function setIslandProps(l, islandId, props) {
    const out = clone(l)
    for (const isl of islands(out))
        if (isl.id === islandId)
            isl.props = Object.assign({}, isl.props, props)
    return out
}
