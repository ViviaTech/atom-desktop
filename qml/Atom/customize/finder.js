.pragma library
.import "places.js" as Places

// Everything on the page by what people would call it (Finder.qml). What there is to find is read off the places' own sheets, all the way
// down, so whatever a place or an add-on has is found without being listed here. tests/test_customize.py.
//   { name, line, words: what else it's called, more: what it can be, icon, where: the way there in words, to: the place, row: which row of it,
//     run, with: what pressing it does instead, far: a page of the system's settings, thing: one of the pictures of a row }

const DEEP = 3
// the rows of pictures: what's on them
const CARDS = {
    Materials: c => c.things("material"), Styles: c => c.things("style"), Icons: c => c.iconThemes, Walls: c => c.walls, Looks: (c, r) => r.of === "mine" ? c.looks : c.ready,
    Faces: (c, r) => c.things("face").filter(f => (f.where || []).indexOf(r.lock ? "lock" : "desktop") >= 0)
}
const SKIP = ["Says", "Note", "Title", "Steps"]

function all(c, pages) {
    const out = []
    for (const p of Places.there(c, Places.all())) {
        out.push({ name: p.name, line: p.line || "", words: p.words || "", more: "", icon: p.icon, where: "", to: [p.id] })
        walk(c, out, [p.id], p.name, 1)
        if (p.adds) for (const r of p.adds(c)) out.push({ name: r.name, line: r.line, words: "widget add new", more: "", icon: r.symbol || r.icon || "add", where: p.adding, run: r.run, with: r.with, to: [p.id] })
    }
    for (const g of pages || []) out.push({ name: g.name, line: g.line || "", words: g.words || "", more: "", icon: "settings", where: "In Settings", far: g.id })
    return out
}
function titled(name, where) {
    if (name !== "Material" || !where) return name
    const parts = where.replace(/, Material$/, "").split(", ")
    const tail = parts[parts.length - 1]
    if (tail === "When a window touches it") return "Taskbar when touched material"
    if (tail === "Its keys") return "Keyboard keys material"
    return tail + " material"
}
function walk(c, out, at, where, n) {
    const s = Places.sheet(c, at)
    if (!s) return
    for (const g of (s.groups || []).concat(s.under ? [{ id: "under", rows: s.under }] : [])) for (const r of (g && g.rows) || []) {
        if (!r || SKIP.indexOf(r.t) >= 0) continue
        const row = g.id + " " + (r.key || r.path || r.t), o = r.path ? r.option || c.option(r.path) || {} : {}
        const raw = r.name || o.name || (r.words ? g.name : "") || "", name = titled(raw, where)
        const shownWhere = raw === "Material" && where.endsWith(", Material") ? where.slice(0, -10) : where
        const one = more => Object.assign({ name: name, line: (r.line !== undefined ? r.line : o.line) || "", words: o.words || r.words || "", more: "", icon: r.icon || s.icon || "", where: shownWhere, to: at, row: row }, more)
        if (r.t === "Door") {
            if (r.whole || !r.to) continue
            out.push(one({ to: at.concat(r.to), row: "" }))
            if (n < DEEP) walk(c, out, at.concat(r.to), where + ", " + raw, n + 1)
        } else if (r.t === "Things") {
            for (const t of r.of) { out.push(one({ name: t.name, line: t.sum || "", icon: t.symbol || "widgets", to: at.concat(t.to), row: "" })); if (n < DEEP) walk(c, out, at.concat(t.to), where + ", " + t.name, n + 1) }
        } else if (r.t === "Acts") {
            if (!r.name) for (const a of r.acts) out.push(one({ name: a.name, line: a.line, icon: a.icon }))
        } else if (r.t === "Add") continue
        else {
            if (name) out.push(one({ more: names(c, r, o) }))
            const cards = CARDS[r.t] ? CARDS[r.t](c, r) : []
            for (const t of cards) if (t.name) out.push(one({ name: t.name, line: t.line || "", words: "", thing: true }))
        }
    }
}
// what it can be, in words
function names(c, r, o) { return (r.of ? r.of.map(a => Array.isArray(a) ? a[1] : a.name || (c.option(a.path) || {}).name || "") : o.kind === "choice" ? c.answers(o).map(a => a[1]) : []).join(" ") }

function plain(s) { return String(s || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/colour/g, "color").replace(/centre/g, "center").replace(/favourite/g, "favorite").replace(/grey/g, "gray").replace(/[^\p{L}\p{N}#]+/gu, " ").trim() }

// The best of `list` for what was typed: each of its words must be somewhere. What's in the name counts most, then what people call it, then
// what it can be, then the rest.
function found(list, typed, most) {
    const q = plain(typed)
    if (!q) return []
    const words = q.split(" ").map(w => w.length > 4 ? w.replace(/s$/, "") : w)
    const word = (x, w) => {
        const n = plain(x.name).split(" "), k = plain(x.words).split(" ")
        if (n[0].startsWith(w)) return n.length === 1 && n[0].length - w.length < 2 ? 0 : 0.6
        if (n.some(y => y.startsWith(w))) return 1
        if (k.some(y => y === w || y === w + "s")) return 1.4
        if (k.some(y => y.startsWith(w))) return 2
        if (w.length > 2 && plain(x.name).indexOf(w) >= 0) return 3
        if (plain(x.more).split(" ").some(y => y.startsWith(w))) return 2.8
        if (plain(x.where).split(" ").some(y => y.startsWith(w))) return 5
        return w.length > 2 && plain(x.line).split(" ").some(y => y.startsWith(w)) ? 6 : 99
    }
    const score = x => {
        const l = words.map(w => word(x, w))
        if (l.indexOf(99) >= 0) return 99
        const named = l.every(s => s <= 1)
        let v = l.reduce((a, b) => a + b, 0) / l.length
        if (words.length > 1 && (" " + plain(x.words) + " ").indexOf(" " + q) >= 0) v = Math.min(v, 0.9)
        const far = x.far ? (named ? 1.2 : 4.5) : 0
        return v + (x.where ? 0.05 : 0) + far + (x.run ? 0.9 : 0) + (x.thing ? 0.5 : 0) + (x.to ? x.to.length * 0.02 : 0)
    }
    const seen = {}
    return list.map((x, i) => [score(x), i, x]).filter(x => x[0] < 90).sort((a, b) => a[0] - b[0] || a[1] - b[1]).map(x => x[2]).filter(x => {
        const id = x.thing ? "thing " + x.name : x.name + "/" + (x.to || []).join("/") + (x.far || "") + (x.run ? "+" : "")
        return !seen[id] && (seen[id] = true)
    }).slice(0, most || 8)
}
