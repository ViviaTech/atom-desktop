.pragma library
// Putting a widget somewhere on the desktop by hand (DeskBench.qml): what it lines up with on the way, and the spot it's then kept as.
// Numbers only: tests/test_customize.py. Boxes are { x, y, w, h } on a screen of w x h.

// a design pixel, in the screen's own (atom/spots.py unit())
function unit(w, h) { return Math.max(0.6, (w >= h ? Math.min(h, w * 0.5625) : w * 0.5625 * 1.35) / 1252) }

// the room it leaves by itself at the edges (atom/options/kinds.py Spot.rest)
const REST = { left: 80, right: 80, top: 70, bottom: 110 }

// The box put at x, y: on the screen, and in line with an edge's room, the middle, or another of `others` where it's within `near` of
// it. -> { x, y, lines: [{ x } or { y }]: what it's in line with }
function put(box, x, y, others, w, h, near) {
    const u = unit(w, h), lines = []
    const one = (at, size, whole, from, to, pos, len) => {
        const marks = [[from, 0], [whole / 2, 0.5], [whole - to, 1]]
        for (const o of others) marks.push([o[pos], 0], [o[pos] + o[len], 1], [o[pos] + o[len] / 2, 0.5], [o[pos], 1], [o[pos] + o[len], 0])
        let best = null
        for (const [mark, side] of marks) {
            const off = Math.abs(at + size * side - mark)
            if (off <= near && (!best || off < best.off - 0.5)) best = { off: off, mark: mark, at: mark - size * side }
        }
        const to_ = Math.max(0, Math.min(whole - size, best ? best.at : at))
        if (best && Math.abs(to_ - best.at) < 1) lines.push({ [pos]: best.mark })
        return to_
    }
    return { x: one(x, box.w, w, REST.left * u, REST.right * u, "x", "w"), y: one(y, box.h, h, REST.top * u, REST.bottom * u, "y", "h"), lines: lines }
}

// Where a box stands, as the setting "place" says it: from the nearest of the nine spots, in design pixels, so it's there on a screen of any
// size too (atom/spots.py by_hand() reads it back)
function spot(box, w, h) {
    const u = unit(w, h), third = (mid, whole, names) => mid < whole / 3 ? names[0] : mid > whole * 2 / 3 ? names[1] : ""
    const col = third(box.x + box.w / 2, w, ["left", "right"]), row = third(box.y + box.h / 2, h, ["top", "bottom"])
    const x = col === "left" ? box.x : col === "right" ? w - box.x - box.w : box.x - (w - box.w) / 2
    const y = row === "top" ? box.y : row === "bottom" ? h - box.y - box.h : box.y - (h - box.h) / 2
    return { at: (row + " " + col).trim() || "middle", x: Math.round(x / u), y: Math.round(y / u) }
}
