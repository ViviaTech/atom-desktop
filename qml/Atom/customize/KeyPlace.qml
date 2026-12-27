import QtQuick

// Where the keys are when a sheet comes: on its first row, and back on what they had opened when you come back to it.
QtObject {
    id: place
    required property var walk                  // panels/parts/Walker.qml
    required property var sheets                // Sheets.qml
    property var left: ({})                     // where they were on each: "taskbar/material" -> { name, box }
    property var wanted: null

    // from one place to another (each a list of { at, name }, the overview first)
    function moved(from, to) {
        const was = from[from.length - 1], now = to[to.length - 1], f = place.walk.focusItem
        const all = Object.assign({}, place.left)
        if (f) all[was.at.join("/")] = { name: place.walk.nameOf(f), box: place.walk.boxOf(f) }
        else delete all[was.at.join("/")]
        place.left = all
        const back = from.length > to.length && to.every((l, i) => l.at.join("/") === from[i].at.join("/"))
        place.wanted = back ? all[now.at.join("/")] || { name: from[to.length].name } : null
    }
    function start() {
        const ss = place.walk.stops(), w = place.wanted
        const same = w ? ss.filter(s => place.walk.nameOf(s) === w.name) : []
        const off = s => { const b = place.walk.boxOf(s); return Math.abs(b.x - w.box.x) + Math.abs(b.y - w.box.y) }
        if (same.length) return w.box ? same.reduce((a, b) => off(b) < off(a) ? b : a) : same[0]
        const rows = place.sheets.front ? place.sheets.front.rows : null
        if (!rows) return null
        const inRows = ss.filter(s => { for (let p = s; p; p = p.parent) if (p === rows) return true; return false })
        if (!inRows.length) return null
        const firstRow = place.walk.placeOf(inRows[0]).group
        const ofRow = inRows.filter(s => place.walk.placeOf(s).group === firstRow)
        return ofRow.find(s => s.on === true) || ofRow[0]
    }
}
