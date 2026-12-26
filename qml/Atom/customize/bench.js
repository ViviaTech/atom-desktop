.pragma library
// The taskbar laid out under its picture (Bench.qml): its islands side by side, larger than they are, start, centre and end apart as on the
// screen. Numbers only: tests/test_customize.py.

var ZONES = ["start", "center", "end"]

// `islands`: [{ id, zone, len, items: [{ id, pos, len }] }], in the bar's own px, positions from the island's start; `thick`: the bar's
// thickness. In a room `width` wide, `gap` between islands, `tall` at most. -> { k: how much larger, islands: { id: { pos, len } }, items: { id: { pos,
// len } } }: what the taskbar editor's edit.js reads as a bar's geometry
function lay(islands, thick, width, gap, tall) {
    const out = { k: 0, islands: {}, items: {} }
    const sum = islands.reduce((n, i) => n + i.len, 0)
    if (!(sum > 0) || !(thick > 0) || !(width > 0)) return out
    const k = out.k = Math.min(tall / thick, Math.max(0, width - gap * (islands.length - 1)) / sum)
    const row = {}, long = {}
    for (const z of ZONES) {
        row[z] = islands.filter(i => i.zone === z)
        long[z] = row[z].reduce((n, i) => n + i.len * k, 0) + gap * Math.max(0, row[z].length - 1)
    }
    const lo = long.start + (row.start.length ? gap : 0), hi = width - long.end - (row.end.length ? gap : 0)
    const from = { start: 0, center: Math.max(lo, Math.min(hi - long.center, (width - long.center) / 2)), end: width - long.end }
    for (const z of ZONES) {
        let at = from[z]
        for (const i of row[z]) {
            out.islands[i.id] = { pos: at, len: i.len * k }
            for (const w of i.items) out.items[w.id] = { pos: at + w.pos * k, len: w.len * k }
            at += i.len * k + gap
        }
    }
    return out
}
