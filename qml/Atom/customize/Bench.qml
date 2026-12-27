pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import "bench.js" as Space
import "../../AtomBar/model.js" as L
import "../../AtomBar/edit.js" as E

// The taskbar in the picture, to put a hand on: its widgets are pressed and dragged where they are, its islands by their names beside it, and what
// isn't on it waits below. There's one taskbar, the real one's own picture (Stage, close by); this only lies over it, as large as the page.
Item {
    id: bench
    required property Ui ui
    required property Here c
    required property var host                  // the page
    required property Stage stage
    required property Carry carry
    property var at: []                         // where the page is
    required property var close                 // where the picture stands: { edge, l, t, r, b, size } (stage.js close())
    readonly property Arrangement arr: bench.c.arrangement
    readonly property Item bar: bench.arr.bar
    readonly property bool flat: bench.arr.horizontal
    readonly property real below: shelf.height  // what the picture leaves free for it

    // ---- from the bar to the page: { x, y, w, h } on that screen -> here, as the picture moves ----
    function here(r) {
        if (!r) return null
        const a = bench.stage.spotOn("taskbar", r.x, r.y), b = bench.stage.spotOn("taskbar", r.x + r.w, r.y + r.h)
        return a && b ? { x: a.x, y: a.y, w: b.x - a.x, h: b.y - a.y } : null
    }
    // a stretch along the bar, as deep as it is
    function along(pos, len) {
        const b = bench.bar
        return b ? bench.here(bench.flat ? { x: b.origin.x + pos, y: b.origin.y + b.crossStart, w: len, h: b.crossLength } : { x: b.origin.x + b.crossStart, y: b.origin.y + pos, w: b.crossLength, h: len }) : null
    }
    // ...and back: where a spot of the page is on it: { along, off: how far from it, px of the page }
    function spot(at) {
        const b = bench.bar, p = b ? bench.stage.spotAt("taskbar", at.x, at.y) : null
        if (!p) return null
        const x = p.x - b.origin.x, y = p.y - b.origin.y, over = (n, most) => Math.max(0, -n, n - most)
        return { along: bench.flat ? x : y, off: (bench.flat ? over(y, b.thickness) : over(x, b.thickness)) * bench.close.size }
    }

    readonly property var shown: bench.arr.islands.map(i => ({ id: i.id, items: i.items.filter(w => w.shows).map(w => String(w.id)) })).filter(i => i.items.length)
    onShownChanged: bench.sync()
    Component.onCompleted: bench.sync()
    function sync() { islands.sync(bench.shown.map(i => i.id)); widgets.sync(bench.shown.reduce((all, i) => all.concat(i.items), [])) }
    KeyedList { id: islands }
    KeyedList { id: widgets }

    component Ring: Rectangle {
        property var on: null                   // { x, y, w, h }
        property bool lit: false
        readonly property real out: bench.ui.d(4)
        visible: !!on && opacity > 0
        x: on ? on.x - out : 0; y: on ? on.y - out : 0; width: on ? on.w + 2 * out : 0; height: on ? on.h + 2 * out : 0
        radius: bench.ui.d(14)
        color: "transparent"
        border { width: bench.ui.d(2.5); color: bench.ui.lens }
        opacity: lit ? 0.5 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
    }

    // ---- its islands, by their names: under it, over one at the top, beside one that stands at a side ----
    Repeater {
        model: islands
        Press {
            id: isl
            required property string key
            property var it: null
            readonly property var itNow: bench.arr.island(isl.key)
            onItNowChanged: if (itNow) it = itNow
            property var on: ({ x: 0, y: 0, w: 0, h: 0 })
            readonly property var boxNow: bench.here(bench.arr.islandRect(isl.key))
            onBoxNowChanged: if (boxNow) on = boxNow
            Component.onCompleted: { if (itNow) it = itNow; if (boxNow) on = boxNow }
            readonly property bool picked: bench.at[1] === isl.key && bench.at.length === 2
            ui: bench.ui
            // (the name of a small island may be wider than it: to where the next one's name begins, or half the way to that island)
            readonly property var free: {
                const i = bench.shown.findIndex(s => s.id === isl.key), me = isl.on
                const of = n => bench.shown[n] ? bench.here(bench.arr.islandRect(bench.shown[n].id)) : null, a = of(i - 1), b = of(i + 1)
                const aside = (n, r) => { const it = bench.arr.island(bench.shown[n].id); return (r.w - (it ? it.name.length : 0) * bench.ui.d(10) - bench.ui.d(20)) / 2 }
                return { l: a ? Math.min((a.x + a.w + me.x) / 2, a.x + a.w - aside(i - 1, a)) : bench.close.l, r: b ? Math.max((me.x + me.w + b.x) / 2, b.x + aside(i + 1, b)) : bench.close.r }
            }
            width: bench.flat ? Math.max(bench.ui.d(34), Math.min(name.implicitWidth + bench.ui.d(20), free.r - free.l)) : name.implicitWidth + bench.ui.d(22)
            height: bench.ui.d(28)
            x: bench.flat ? Math.max(free.l, Math.min(free.r - width, on.x + (on.w - width) / 2)) : bench.close.edge === "right" ? on.x - width - bench.ui.d(12) : on.x + on.w + bench.ui.d(12)
            y: bench.close.edge === "top" ? on.y - height - bench.ui.d(5) : bench.flat ? on.y + on.h + bench.ui.d(6) : on.y + (on.h - height) / 2
            radius: bench.ui.d(9)
            label: it ? it.name + ", an island" : ""
            line: "Its place, its look, and what's on it. Drag it to move it, or hold Enter."
            drags: true
            onPressed: bench.host.go(["taskbar", isl.key])
            readonly property var what: ({ kind: "island", id: isl.key, name: it ? it.name : "", symbol: "crop_7_5" })
            onLifted: at => { islands.keep = isl.key; bench.carry.lift(isl.what, bench, at) }
            grips: true
            onGripped: { islands.keep = isl.key; bench.carry.take(isl.what, bench) }
            onMoved: at => bench.carry.move(at)
            onDropped: at => { bench.carry.drop(at); islands.keep = "" }
            onKept: { bench.carry.cancel(); islands.keep = "" }
            opacity: itNow && boxNow ? 1 : 0
            Rectangle {
                anchors.fill: parent
                radius: isl.radius
                color: isl.lit || isl.picked ? bench.ui.g2 : "transparent"
                Rectangle { visible: !bench.flat; z: -1; anchors.fill: parent; radius: isl.radius; color: C.alpha(bench.ui.pal.surfaceLowest, 0.72) }      // (over the picture there)
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            Label { id: name; anchors.centerIn: parent; ui: bench.ui; size: 15; weight: Font.DemiBold; dim: !(isl.lit || isl.picked); text: isl.it ? isl.it.name : ""; width: Math.min(implicitWidth, isl.width - bench.ui.d(8)) }
            Ring { parent: rings; on: isl.on; lit: isl.lit && !isl.picked }
        }
    }
    Item { id: rings }
    Repeater {
        model: widgets
        Press {
            id: wid
            required property string key
            property var it: null
            readonly property var itNow: bench.arr.things[wid.key] || null
            onItNowChanged: if (itNow) it = itNow
            property var on: ({ x: 0, y: 0, w: 0, h: 0 })
            readonly property var boxNow: bench.here(bench.arr.rectOf(wid.key))
            onBoxNowChanged: if (boxNow) on = boxNow
            Component.onCompleted: { if (itNow) it = itNow; if (boxNow) on = boxNow }
            readonly property bool mine: !!bench.carry.held && bench.carry.held.kind === "item" && String(bench.carry.held.id) === wid.key
            ui: bench.ui
            x: on.x; y: on.y; width: on.w; height: on.h
            radius: bench.ui.d(12)
            ringGap: 0
            label: it ? it.name : ""
            line: it ? it.line || "Its settings. Drag it to move it, or hold Enter." : ""
            drags: true
            onPressed: bench.host.go(bench.arr.path(wid.key))
            readonly property var what: ({ kind: "item", id: it ? it.id : 0, name: it ? it.name : "", icon: it ? it.icon : "", symbol: it ? it.symbol : "" })
            onLifted: at => { widgets.keep = wid.key; bench.carry.lift(wid.what, bench, at) }
            grips: true
            onGripped: { widgets.keep = wid.key; bench.carry.take(wid.what, bench) }
            onMoved: at => bench.carry.move(at)
            onDropped: at => { bench.carry.drop(at); widgets.keep = "" }
            onKept: { bench.carry.cancel(); widgets.keep = "" }
            opacity: boxNow ? 1 : 0
            Rectangle { anchors { fill: parent; margins: bench.ui.d(2) } radius: bench.ui.d(11); color: C.alpha(bench.ui.ink, wid.mine ? 0.22 : 0.12); opacity: wid.lit && !bench.carry.held || wid.mine ? 1 : 0; Behavior on opacity { NumberAnimation { duration: Tokens.fast } } }
        }
    }
    Label { visible: !!bench.bar && !islands.count; x: bench.close.l + bench.ui.d(24); y: bench.close.b - bench.ui.d(60); ui: bench.ui; dim: true; text: "Nothing on it. Drag something here." }

    // where what's in hand from the shelf would go in
    property var into: null
    Rectangle {
        readonly property var on: { void bench.stage.now; return bench.into && bench.bar ? bench.along(Space.gap(bench.into, bench.arr.layout, bench.bar.geo, bench.bar.length), 0) : null }
        readonly property real thin: bench.ui.d(4)
        x: !on ? 0 : bench.flat ? on.x - thin / 2 : on.x - thin; y: !on ? 0 : bench.flat ? on.y - thin : on.y - thin / 2
        width: !on || bench.flat ? thin : on.w + 2 * thin; height: !on || !bench.flat ? thin : on.h + 2 * thin
        radius: thin / 2
        color: bench.ui.lens
        visible: !!on
        Behavior on x { enabled: !!bench.into && bench.flat; NumberAnimation { duration: Tokens.fast } }
        Behavior on y { enabled: !!bench.into && !bench.flat; NumberAnimation { duration: Tokens.fast } }
    }

    Shelf {
        id: shelf
        x: bench.close.l
        y: bench.height - bench.ui.d(24 + 28 + 8) - height
        width: (bench.close.edge === "bottom" ? bench.width - bench.ui.d(50) : bench.width - bench.ui.d(50 + 620 + 34)) - bench.close.l
        lines: bench.height < bench.ui.d(1050) ? 1 : 2
        ui: bench.ui; carry: bench.carry; taker: bench
        name: "Not on the taskbar"
        hint: "Drag one onto it, or press it: it gets an island of its own"
        more: "All of them"
        readonly property var whose: ({ atom: "Atom", module: "Add-on", button: "Button", kde: "KDE" })
        chips: bench.arr.away.map(w => ({ key: "away " + w.id, kind: "item", id: w.id, name: w.name, icon: w.icon, symbol: w.symbol, from: "Put away", line: "It comes back as it was. " + w.line }))
            .concat(bench.arr.more.map(w => ({ key: "new " + w.id, kind: "new", id: w.id, name: w.name, icon: w.icon, symbol: w.symbol, from: shelf.whose[w.group] || "", line: w.description || "" })))
        onChosen: q => { if (q.kind === "item") bench.arr.putBack(q.id); else bench.arr.add(q.id, null) }
        onAll: bench.host.go(["taskbar", "all"])
    }

    // ---- what's in hand (Carry.qml): on the bar it shows where it would be; over the shelf it's put away ----
    function lifted(what) { bench.arr.lift() }
    // one of them in hand, from a button of its sheet: "island" or "item"
    function pick(kind, id) {
        const it = kind === "island" ? bench.arr.island(id) : bench.arr.things[id]
        if (!it) return
        if (kind === "island") islands.keep = id; else widgets.keep = String(id)
        bench.carry.take({ kind: kind, id: id, name: it.name, icon: it.icon || "", symbol: it.symbol || "crop_7_5" }, bench)
    }
    readonly property real near: bench.ui.d(46)       // so far off it, it's still on it
    function takes(at) { const p = bench.spot(at); return !!p && p.off < bench.near }
    function over(what, at) {
        const p = bench.spot(at), arr = bench.arr, off = at.y > shelf.y - bench.ui.d(8), on = !!p && !off && p.off < bench.near
        const geo = bench.bar ? bench.bar.geo : null, long = bench.bar ? bench.bar.length : 0
        bench.into = null
        if (what.kind === "new") {
            bench.into = on ? E.itemPlaceAt(arr.layout, -1, geo, p.along, long) : null
            return on ? "Let go to put it there." : "Over the taskbar it finds its place."
        }
        if (!on) {
            arr.show(!off ? arr.from : what.kind === "island" ? E.removeIsland(arr.from, what.id) : L.insert(arr.from, what.id, { stash: true }))
            return off ? "Let go to put " + (what.kind === "island" ? "them" : "it") + " away, settings and all." : "Let go and it stays where it was. Down here it's put away."
        }
        if (what.kind === "island") arr.show(arr.island(what.id) ? E.putIsland(arr.layout, what.id, E.islandPlaceAt(arr.layout, what.id, geo, p.along, long)) : arr.from)
        else { const to = E.itemPlaceAt(arr.layout, what.id, geo, p.along, long); if (to) arr.show(E.putItem(arr.layout, what.id, to)) }
        return "Let go to leave it there."
    }
    // with the keys: a place along it, whichever way it runs, and away from it off the bar (towards it again: back where it was)
    function step(what, dx, dy) {
        const arr = bench.arr, isl = what.kind === "island", on = isl ? !!arr.island(what.id) : !!arr.islandOf(what.id), edge = bench.close.edge
        const by = bench.flat ? dx : dy, out = edge === "left" ? dx : edge === "right" ? -dx : dy
        if (out > 0 && on) arr.show(isl ? E.removeIsland(arr.layout, what.id) : L.insert(arr.layout, what.id, { stash: true }))
        else if (out < 0 && !on) arr.show(arr.from)
        else if (by && on) arr.show(isl ? E.putIsland(arr.layout, what.id, E.stepIsland(arr.layout, what.id, E.islandPlace(arr.layout, what.id), by))
                                        : E.putItem(arr.layout, what.id, E.stepItem(arr.layout, what.id, E.itemPlace(arr.layout, what.id), by)))
        const away = edge === "left" ? "Right" : edge === "right" ? "Left" : "Down", back = edge === "left" ? "Left" : edge === "right" ? "Right" : "Up"
        return (isl ? arr.island(what.id) : arr.islandOf(what.id)) ? what.name + " is in hand. " + away + " takes it off the taskbar." : "Enter puts it away, settings and all. " + back + " brings it back."
    }
    function drop(what, at) {
        if (at) bench.over(what, at)
        islands.keep = widgets.keep = ""
        const to = bench.into, arr = bench.arr
        bench.into = null
        if (what.kind === "new") { arr.from = null; if (to) arr.add(what.id, to); return }
        const gone = what.kind === "island" ? !arr.island(what.id) : !arr.islandOf(what.id)
        arr.keep(arr.layout, what.name + (gone ? " put away" : arr.from && arr.from.stash.indexOf(Number(what.id)) >= 0 ? " is back on the taskbar" : " moved"))
        if (at || gone) bench.host.go(gone ? ["taskbar"] : what.kind === "island" ? ["taskbar", what.id] : arr.path(what.id))
    }
    function back(what) { islands.keep = widgets.keep = ""; bench.into = null; bench.arr.back() }
}
