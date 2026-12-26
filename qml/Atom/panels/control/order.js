.pragma library
// Which switches the control center shows, and in what order (settings control.order and control.hidden: ids;
// tests/qml/tst_order.qml). What the settings don't know yet (a new module's switch) goes to the end, shown.

function arrange(ids, order, off) {
    const o = Array.isArray(order) ? order : [], h = Array.isArray(off) ? off : []
    const known = o.filter((id, i) => ids.indexOf(id) >= 0 && o.indexOf(id) === i)
    // one that isn't in the order comes after the one it follows by default
    const out = known.slice()
    ids.forEach((id, i) => {
        if (out.indexOf(id) >= 0) return
        const before = ids.slice(0, i).reverse().find(b => out.indexOf(b) >= 0)
        out.splice(before === undefined ? (known.length ? out.length : i) : out.indexOf(before) + 1, 0, id)
    })
    return out.map(id => ({ id: id, shown: h.indexOf(id) < 0 }))
}
// `id` moved by `by` places
function move(ids, id, by) {
    const i = ids.indexOf(id), j = Math.max(0, Math.min(ids.length - 1, i + by))
    if (i < 0 || i === j) return ids
    const out = ids.slice()
    out.splice(i, 1)
    out.splice(j, 0, id)
    return out
}
function toggle(off, id, shown) {
    const h = (Array.isArray(off) ? off : []).filter(x => x !== id)
    return shown ? h : h.concat([id])
}
