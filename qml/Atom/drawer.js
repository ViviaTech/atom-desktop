.pragma library

// Where the app drawer stands: on the edge that was chosen for it (atom/options: strip.edge), never on one with a taskbar.
const ACROSS = { top: "bottom", bottom: "top", left: "right", right: "left" }

// wish: the chosen edge; taken: the edges of this screen that have a taskbar. One of those: the edge across from it, or any
// other that's left. "" when every edge has a taskbar.
function edge(wish, taken) {
    const w = wish in ACROSS ? wish : "top"
    return [w, ACROSS[w], "top", "bottom", "right", "left"].find(e => taken.indexOf(e) < 0) || ""
}

// What it takes of the screen `s` where it stands (its rect r, or null), as the gap on each side
function gaps(r, s) {
    const g = { left: 0, top: 0, right: 0, bottom: 0 }
    if (!r || !s) return g
    if (r.height > r.width) {
        if (r.x - s.virtualX < s.width / 2) g.left = Math.max(0, Math.round(r.x + r.width - s.virtualX))
        else g.right = Math.max(0, Math.round(s.virtualX + s.width - r.x))
    } else if (r.y - s.virtualY < s.height / 2) g.top = Math.max(0, Math.round(r.y + r.height - s.virtualY))
    else g.bottom = Math.max(0, Math.round(s.virtualY + s.height - r.y))
    return g
}
