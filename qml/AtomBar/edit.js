.pragma library
.import "model.js" as M
// The moves of arranging a taskbar (docs/taskbar/README.md 4.7), as pure functions over a bar's layout (model.js): where a
// widget or an island can go, putting it there, and which of those places a point along the bar means. A place is
// read on the layout WITHOUT the thing that moves ("m0"), so who moves it keeps the layout it grabbed and applies each
// new place to it, never to the last preview:
//   widget  {zone, kind: "new", index}            its own island at position `index` of the zone
//           {zone, kind: "into", island, index}   into the zone's island `island`, at `index` among its widgets
//   island  {zone, index}
// A widget alone in its island moves WITH its island (id and props: the launcher stays the jewel) unless it joins
// another one. Tested by tests/qml/tst_atombar_edit.qml (tests/test_atombar.py).

function _clamp(i, n) {
    return i < 0 || i > n ? n : i
}

function samePlace(a, b) {
    return !!a && !!b && a.zone === b.zone && a.kind === b.kind && a.index === b.index && a.island === b.island
}

// ---- widgets ----
// every place a widget can take, in bar order (start, centre, end; along each zone)
function itemPlaces(l, applet) {
    const m0 = M.remove(l, applet), out = []
    for (const z of M.ZONES) {
        const list = m0.zones[z]
        for (let i = 0; i <= list.length; i++) {
            out.push({ zone: z, kind: "new", index: i })
            if (i < list.length)
                for (let k = 0; k <= list[i].items.length; k++)
                    out.push({ zone: z, kind: "into", island: i, index: k })
        }
    }
    return out
}

// where it is now, as a place (null: in the stash, or not on the bar)
function itemPlace(l, applet) {
    const loc = M.locate(l, applet)
    if (!loc || loc.stash)
        return null
    if (l.zones[loc.zone][loc.island].items.length === 1)
        return { zone: loc.zone, kind: "new", index: loc.island }
    return { zone: loc.zone, kind: "into", island: loc.island, index: loc.index }
}

// the layout with the widget at `p` (a place of itemPlaces(l, applet)); a widget not on the bar yet comes in
function putItem(l, applet, p) {
    const a = Number(applet)
    const loc = M.locate(l, a)
    const lone = !!loc && !loc.stash && l.zones[loc.zone][loc.island].items.length === 1
    const own = lone ? M.clone(l.zones[loc.zone][loc.island]) : null
    const out = M.remove(l, a)
    if (!p || M.ZONES.indexOf(p.zone) < 0)
        return M.clone(l)
    const list = out.zones[p.zone]
    if (p.kind === "into" && p.island >= 0 && p.island < list.length) {
        const items = list[p.island].items
        items.splice(_clamp(p.index, items.length), 0, a)
        return out
    }
    const isl = own || { id: M.newIslandId(out), items: [a], props: {} }
    if (own)
        isl.items = [a]
    list.splice(_clamp(p.index, list.length), 0, isl)
    return out
}

// the next place along the bar from `p` (dir +1 / -1), or p at either end
function stepItem(l, applet, p, dir) {
    const all = itemPlaces(l, applet)
    const at = all.findIndex(x => samePlace(x, p))
    if (at < 0)
        return all.length ? all[0] : p
    return all[Math.max(0, Math.min(all.length - 1, at + dir))]
}

// ---- islands ----
function _withoutIsland(l, islandId) {
    const out = M.clone(l)
    let isl = null
    for (const z of M.ZONES) {
        const i = out.zones[z].findIndex(x => x.id === islandId)
        if (i >= 0) {
            isl = out.zones[z].splice(i, 1)[0]
            break
        }
    }
    return { m0: out, island: isl }
}

function islandPlaces(l, islandId) {
    const m0 = _withoutIsland(l, islandId).m0, out = []
    for (const z of M.ZONES)
        for (let i = 0; i <= m0.zones[z].length; i++)
            out.push({ zone: z, index: i })
    return out
}

function islandPlace(l, islandId) {
    for (const z of M.ZONES) {
        const i = l.zones[z].findIndex(x => x.id === islandId)
        if (i >= 0)
            return { zone: z, index: i }
    }
    return null
}

function putIsland(l, islandId, p) {
    const w = _withoutIsland(l, islandId)
    if (!w.island || !p || M.ZONES.indexOf(p.zone) < 0)
        return M.clone(l)
    const list = w.m0.zones[p.zone]
    list.splice(_clamp(p.index, list.length), 0, w.island)
    return w.m0
}

function stepIsland(l, islandId, p, dir) {
    const all = islandPlaces(l, islandId)
    const at = all.findIndex(x => x.zone === p.zone && x.index === p.index)
    if (at < 0)
        return all.length ? all[0] : p
    return all[Math.max(0, Math.min(all.length - 1, at + dir))]
}

function removeIsland(l, islandId) {
    const w = _withoutIsland(l, islandId)
    if (w.island)
        w.m0.stash = w.m0.stash.concat(w.island.items)
    return w.m0
}

// a widget into an island of its own, right after the one it was in
function splitItem(l, applet) {
    const loc = M.locate(l, applet)
    if (!loc || loc.stash || l.zones[loc.zone][loc.island].items.length < 2)
        return M.clone(l)
    return putItem(l, applet, { zone: loc.zone, kind: "new", index: loc.island + 1 })
}

// ---- a point along the bar ----
// Which zone a point in empty bar space belongs to: the centre band (the centre zone's islands, else a band round
// the middle), the start before it, the end after it.
function zoneAt(l, geo, along, length, skip) {
    let lo = Infinity, hi = -Infinity
    for (const isl of l.zones.center) {
        const g = geo.islands[isl.id]
        if (!g || g.len <= 0 || isl.id === skip)
            continue
        lo = Math.min(lo, g.pos)
        hi = Math.max(hi, g.pos + g.len)
    }
    const band = Math.max(80, length * 0.06)
    if (lo > hi) {
        lo = length / 2 - band
        hi = length / 2 + band
    } else {
        lo -= 24
        hi += 24
    }
    return along < lo ? "start" : along > hi ? "end" : "center"
}

// the place a widget dragged to `along` (px along the bar, as geo counts) takes. `shown` is the layout the bar shows
// now (the widget at its last place), `geo` the bar's targets for it (Bar.geo).
function itemPlaceAt(shown, applet, geo, along, length) {
    const a = Number(applet)
    const cur = itemPlace(shown, a)
    const m0 = M.remove(shown, a)
    // over an island: into it (its own: where it is)
    for (const z of M.ZONES) {
        for (const isl of shown.zones[z]) {
            const g = geo.islands[isl.id]
            if (!g || g.len <= 0 || along < g.pos || along > g.pos + g.len)
                continue
            const i = m0.zones[z].findIndex(x => x.id === isl.id)
            if (i < 0 || (isl.items.length === 1 && isl.items[0] === a))
                return cur
            let k = 0
            for (const id of isl.items) {
                if (id === a)
                    continue
                const gi = geo.items[id]
                if (gi && gi.len > 0 && gi.pos + gi.len / 2 < along)
                    k++
            }
            return { zone: z, kind: "into", island: i, index: k }
        }
    }
    // between islands: a new island there
    const z = zoneAt(m0, geo, along, length, "")
    let k = 0
    for (const isl of m0.zones[z]) {
        const g = geo.islands[isl.id]
        if (g && g.len > 0 && g.pos + g.len / 2 < along)
            k++
    }
    const p = { zone: z, kind: "new", index: k }
    // (right beside its own island: that's where it is)
    return cur && cur.kind === "new" && cur.zone === z && cur.index === k ? cur : p
}

function islandPlaceAt(shown, islandId, geo, along, length) {
    const g0 = geo.islands[islandId]
    if (g0 && along >= g0.pos && along <= g0.pos + g0.len)
        return islandPlace(shown, islandId)
    const m0 = _withoutIsland(shown, islandId).m0
    const z = zoneAt(m0, geo, along, length, islandId)
    let k = 0
    for (const isl of m0.zones[z]) {
        const g = geo.islands[isl.id]
        if (g && g.len > 0 && g.pos + g.len / 2 < along)
            k++
    }
    return { zone: z, index: k }
}

// ---- arrangements (atom/bar.py arrangements()) ----
// the id of the one a layout is in now ("" = one of your own); `name(applet id)`: its widget as a template says it
function arrangementOf(l, layouts, name) {
    const say = zones => ["start", "center", "end"].map(z => (zones[z] || []).map(i => (i.widgets || i.items.map(name)).join(",")).join("|")).join("//")
    const now = say(l.zones)
    const a = (layouts || []).find(x => say(x.template.zones) === now)
    return a ? a.id : ""
}

// ---- names ----
// what an island is called on its tag: its role, its id when it's one of the template's names, else its first
// widget's name (`names`: applet id -> a widget's name)
var KNOWN = { launcher: "Launcher", pins: "App icons", meters: "Meters", status: "Status", clock: "Clock" }
function islandName(isl, names) {
    if (!isl)
        return ""
    if (KNOWN[isl.id])
        return KNOWN[isl.id]
    const first = isl.items.length ? names[isl.items[0]] : ""
    if (first)
        return isl.items.length > 1 ? first + " +" + (isl.items.length - 1) : first
    return isl.id
}
