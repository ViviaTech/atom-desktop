.pragma library
// The taskbar in its picture (Bench.qml). Numbers only: tests/test_customize.py.

// Where, along the bar, the gap is that a new widget would go into: `place` (AtomBar's edit.js), `layout` the bar's, `geo` where its islands and widgets are, `length`
// how long it is. All in the bar's own px.
function gap(place, layout, geo, length) {
    const row = layout.zones[place.zone] || [], shown = i => geo.islands[i.id] && geo.islands[i.id].len > 0, on = a => geo.items[a] && geo.items[a].len > 0
    if (place.kind === "into") {
        const isl = row[place.island], before = isl.items.slice(0, place.index).filter(on).pop(), first = isl.items.find(on)
        return before !== undefined ? geo.items[before].pos + geo.items[before].len : first !== undefined ? geo.items[first].pos : geo.islands[isl.id] ? geo.islands[isl.id].pos : 0
    }
    const next = row.slice(place.index).find(shown), last = row.slice(0, place.index).filter(shown).pop()
    const end = last && geo.islands[last.id].pos + geo.islands[last.id].len
    if (next && last) return (end + geo.islands[next.id].pos) / 2
    if (next) return Math.max(0, geo.islands[next.id].pos - 8)
    if (last) return Math.min(length, end + 8)
    return place.zone === "start" ? 0 : place.zone === "end" ? length : length / 2
}
