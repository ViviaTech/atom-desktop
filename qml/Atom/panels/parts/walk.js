.pragma library
// The key walk of the panels (Walker.qml): which stop the arrows go to, on boxes alone (testable offscreen:
// tests/qml/tst_walk.qml). A box is {x, y, width, height} in the panel's coordinates; a stop is {box, col}.

// the nearest stop from `a` (in column `col`) in a direction (dx, dy: one of them +-1): one in line with it (above,
// below, beside) before any off to the side, then the distance along the way, then the centres (so a wide row under
// two tiles picks the nearer one); Up/Down stay in their column (-1: a row across all of them), and Left/Right come to such a row
// only when no column is that way. Returns its index, or -1.
function nearest(a, col, stops, dx, dy, tol) {
    const t = tol || 0
    let best = -1, score = Infinity
    for (let i = 0; i < stops.length; i++) {
        const s = stops[i], b = s.box
        if (!b || b === a) continue
        const along = dx > 0 ? b.x - (a.x + a.width) : dx < 0 ? a.x - (b.x + b.width)
                    : dy > 0 ? b.y - (a.y + a.height) : a.y - (b.y + b.height)
        if (along < -t) continue
        if (dy !== 0 && s.col !== col && s.col !== -1 && col !== -1) continue
        const off = dx !== 0 ? Math.max(0, b.y - (a.y + a.height), a.y - (b.y + b.height))
                             : Math.max(0, b.x - (a.x + a.width), a.x - (b.x + b.width))
        const mid = dx !== 0 ? Math.abs((b.y + b.height / 2) - (a.y + a.height / 2)) : Math.abs((b.x + b.width / 2) - (a.x + a.width / 2))
        const up = dx !== 0 && off > 0 && s.col === -1 && col !== -1
        const sc = (up ? 1000000 : 0) + (off > 0 ? 100000 + 4 * off : 0) + Math.max(0, along) + 0.05 * mid
        if (sc < score) { score = sc; best = i }
    }
    return best
}

// groups in reading order (the rows across, then each column from the left, top to bottom): [{col, y}] -> their indexes
function readingOrder(groups) {
    return groups.map((g, i) => i).sort((p, q) => groups[p].col - groups[q].col || groups[p].y - groups[q].y)
}

// what has the keys around an item (a panel: it has takeKeys()); null: nothing does
function keeper(item) {
    for (let p = item ? item.parent : null; p; p = p.parent) if (p.takeKeys) return p
    return null
}

// the group Tab (dir 1) or Shift+Tab (-1) goes to from position `at` of `n` (-1: none yet), wrapping round
function stepGroup(at, n, dir) {
    if (n <= 0) return -1
    if (at < 0) return dir > 0 ? 0 : n - 1
    return ((at + dir) % n + n) % n
}
