.pragma library
// Where islands and items sit ALONG an Atom Bar (docs/taskbar/README.md 4.4). Pure: it reads sizes, returns
// positions; the bar maps "along" to x (horizontal) or y (vertical) and mirrors it for right-to-left.
//
// place(spec) with
//   spec.length    the bar's length (px)
//   spec.zones     {start: [island], center: [island], end: [island]}
//                  island = {id, items: [{id, min, pref, max, fill, visible}], pad}   (an item's size along the bar;
//                  pad: optional, inside the island at both ends, over metrics.padAlong)
//   spec.metrics   {padAlong, itemSpacing, islandGap, zoneGap}                     (from the bar's style)
//   spec.rtl       mirror everything
// returns {islands: {id: {pos, len, zone}}, items: {id: {pos, len}}, natural, fits}
//   natural = the length everything wants (what a "Fit content" bar asks Plasma for); fits = natural <= length.
// An item's length: pref when set (> 0) else min, kept within [min, max] (max <= 0 = no limit). Hidden items take
// no room and no spacing; an island with no visible item takes no room either. Items that fill share what's left.
// Short of room, items give up what they have over their minimum, in proportion to it (as Qt's layouts do: KDE's
// panel let a widget such as Glimpse take "whatever room is left" between its minimum and preferred length).
// Tested by tests/qml/tst_atombar_geometry.qml (tests/test_atombar.py).

var ZONES = ["start", "center", "end"]

function _num(v, d) {
    const n = Number(v)
    return isFinite(n) ? n : d
}

function itemLength(it) {
    if (!it || it.visible === false)
        return 0
    const min = Math.max(0, _num(it.min, 0))
    const max = _num(it.max, 0) > 0 ? _num(it.max, 0) : Infinity
    const pref = _num(it.pref, 0) > 0 ? _num(it.pref, 0) : min
    return Math.max(min, Math.min(max, pref))
}

function _metrics(m) {
    m = m || {}
    return {
        padAlong: Math.max(0, _num(m.padAlong, 0)),
        itemSpacing: Math.max(0, _num(m.itemSpacing, 0)),
        islandGap: Math.max(0, _num(m.islandGap, 16)),
        zoneGap: Math.max(0, _num(m.zoneGap, 16))
    }
}

function _pad(isl, m) {
    const p = isl ? _num(isl.pad, -1) : -1
    return p >= 0 ? p : m.padAlong
}

// one island's natural length, with each item's length (extra = what an item gets on top: a filling item's share,
// or, negative, what it gives up)
function _island(isl, m, extra) {
    const items = (isl && isl.items) || []
    const lens = []
    let sum = 0, n = 0
    for (const it of items) {
        let len = itemLength(it)
        if (len > 0 || (it && it.visible !== false && it.fill)) {
            if (extra && extra[it.id])
                len = Math.max(0, len + extra[it.id])
            n++
        }
        lens.push(len)
        sum += len
    }
    const shown = n > 0
    const len = shown ? sum + _pad(isl, m) * 2 + m.itemSpacing * Math.max(0, n - 1) : 0
    return { len: len, lens: lens, shown: shown }
}

function _zone(list, m, extra) {
    const out = []
    let len = 0, n = 0
    for (const isl of (list || [])) {
        const r = _island(isl, m, extra)
        out.push(r)
        if (r.shown) { len += r.len; n++ }
    }
    return { islands: out, len: len + m.islandGap * Math.max(0, n - 1), shown: n > 0 }
}

function _measure(zones, m, extra) {
    const z = {}
    for (const k of ZONES)
        z[k] = _zone(zones[k], m, extra)
    const shown = ZONES.filter(k => z[k].shown)
    const natural = shown.reduce((s, k) => s + z[k].len, 0) + m.zoneGap * Math.max(0, shown.length - 1)
    return { z: z, natural: natural }
}

function place(spec) {
    const length = Math.max(0, _num(spec.length, 0))
    const zones = spec.zones || {}
    const m = _metrics(spec.metrics)
    let meas = _measure(zones, m, null)
    const natural = meas.natural

    // what's left goes to the items that fill, in equal shares (each within its max)
    const fills = []
    for (const k of ZONES)
        for (const isl of (zones[k] || []))
            for (const it of (isl.items || []))
                if (it && it.fill && it.visible !== false)
                    fills.push(it)
    if (fills.length && length > natural) {
        let left = length - natural
        const extra = {}
        let open = fills.slice()
        // (two rounds: what a capped item can't take goes to the others)
        for (let round = 0; round < 2 && open.length && left > 0.5; round++) {
            const share = left / open.length
            const next = []
            for (const it of open) {
                const room = (_num(it.max, 0) > 0 ? _num(it.max, 0) : Infinity) - itemLength(it) - (extra[it.id] || 0)
                const give = Math.max(0, Math.min(share, room))
                extra[it.id] = (extra[it.id] || 0) + give
                left -= give
                if (give >= share - 1e-6)
                    next.push(it)
            }
            open = next
        }
        meas = _measure(zones, m, extra)
    } else if (length < natural - 0.5) {
        // short of room: each item gives up part of what it has over its minimum
        const extra = {}
        let slack = 0
        for (const k of ZONES)
            for (const isl of (zones[k] || []))
                for (const it of (isl.items || [])) {
                    const s = itemLength(it) - Math.max(0, _num(it && it.min, 0))
                    if (s > 0) {
                        extra[it.id] = -s
                        slack += s
                    }
                }
        if (slack > 0) {
            const k = Math.min(1, (natural - length) / slack)
            for (const id in extra)
                extra[id] *= k
            meas = _measure(zones, m, extra)
        }
    }

    const z = meas.z
    const out = { islands: {}, items: {}, natural: natural, fits: natural <= length + 0.5 }
    function lay(k, start) {
        let pos = start
        const list = zones[k] || []
        for (let i = 0; i < list.length; i++) {
            const isl = list[i], r = z[k].islands[i]
            if (!r.shown) {
                out.islands[isl.id] = { pos: pos, len: 0, zone: k }
                for (const it of (isl.items || []))
                    out.items[it.id] = { pos: pos, len: 0 }
                continue
            }
            out.islands[isl.id] = { pos: pos, len: r.len, zone: k }
            let p = pos + _pad(isl, m)
            let first = true
            for (let j = 0; j < isl.items.length; j++) {
                const it = isl.items[j], len = r.lens[j]
                const counts = len > 0 || (it && it.visible !== false && it.fill)
                if (counts && !first)
                    p += m.itemSpacing
                out.items[it.id] = { pos: p, len: len }
                if (counts) { p += len; first = false }
            }
            pos += r.len + m.islandGap
        }
    }
    const startEnd = z.start.shown ? z.start.len : 0
    const endLen = z.end.shown ? z.end.len : 0
    lay("start", 0)
    lay("end", length - endLen)
    if (z.center.shown) {
        // centred on the bar, pushed aside by the start and end zones rather than overlapping them
        const lo = z.start.shown ? startEnd + m.zoneGap : 0
        const hi = length - (z.end.shown ? endLen + m.zoneGap : 0) - z.center.len
        let c = (length - z.center.len) / 2
        c = hi >= lo ? Math.min(Math.max(c, lo), hi) : lo
        lay("center", c)
    }
    if (spec.rtl) {
        for (const id in out.islands) { const r = out.islands[id]; r.pos = length - r.pos - r.len }
        for (const id in out.items) { const r = out.items[id]; r.pos = length - r.pos - r.len }
    }
    return out
}

// The fit step (Rice/BarFit.qml's contract): how much the widgets give up to fit the bar. `fits(id)` gives a widget's
// riceFit, its length at each step 0..last (a short list repeats its last length), or null: then it counts at its
// natural length (an item that fills at its least). Those lengths never depend on the step in use, so giving
// something up never makes the sum say "take it back". Returns {step, needs}: the first step whose natural length
// fits (else the last) and the natural length at each step.
function fitStep(spec, fits, last) {
    const n = last === undefined ? 4 : last
    const needs = []
    for (let k = 0; k <= n; k++) {
        const zones = {}
        for (const z of ZONES) {
            zones[z] = ((spec.zones && spec.zones[z]) || []).map(isl => ({
                id: isl.id,
                pad: isl.pad,
                items: (isl.items || []).map(it => {
                    const f = it && it.visible !== false ? fits(it.id) : null
                    if (f && f.length !== undefined) {
                        const w = f.length ? _num(f[Math.min(k, f.length - 1)], 0) : 0
                        return { id: it.id, min: w, pref: w, max: w, fill: false, visible: true }
                    }
                    return it && it.fill ? Object.assign({}, it, { pref: 0, max: _num(it.min, 0), fill: false }) : it
                })
            }))
        }
        needs.push(place({ length: spec.length, zones: zones, metrics: spec.metrics }).natural)
    }
    let step = n
    for (let k = 0; k < needs.length; k++) {
        if (needs[k] <= spec.length + 0.5) {
            step = k
            break
        }
    }
    return { step: step, needs: needs }
}

// When the widgets don't fit even at the last step (a very thick bar on a short edge), what they draw gets smaller
// instead of running into each other: how much of its size it keeps, 1 down to `least`. `needs` is the natural length
// at the last step with the share `now` in use. Taking size back never asks for more room than there is (what doesn't
// grow along is counted as if it did), and only a real step is taken, so this settles.
function squeeze(length, needs, now, least) {
    const low = least === undefined ? 0.6 : least
    const s = _num(now, 1) > 0 ? _num(now, 1) : 1
    if (!(length > 0) || !(needs > 0))
        return s
    const want = Math.max(low, Math.min(1, Math.floor(s * length / needs * 100) / 100))
    return needs > length + 0.5 ? Math.min(s, want) : want >= s + 0.02 || want === 1 ? want : s
}
