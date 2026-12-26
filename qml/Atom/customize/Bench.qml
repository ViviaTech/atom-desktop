pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import "bench.js" as Space
import "../../AtomBar/model.js" as L
import "../../AtomBar/edit.js" as E

// The taskbar under its picture, larger: its islands side by side, each its real self (a piece of the window's own stream), with what's not
// on it below. Press an island or a widget for its settings; drag one along, onto another island, or off; drag one in from the shelf.
Item {
    id: bench
    required property Ui ui
    required property Here c
    required property var host                  // the page
    required property Stage stage
    required property Carry carry
    readonly property Arrangement arr: bench.c.arrangement
    readonly property Item bar: bench.arr.bar
    readonly property var at: bench.host.at
    height: shelf.y + shelf.height

    // ---- the measures: the bar's own, larger ----
    readonly property real head: ui.d(28)
    readonly property real thick: bench.bar ? bench.bar.crossLength : 0
    readonly property var spans: {
        const b = bench.bar, out = []
        if (!b) return out
        for (const i of bench.arr.islands) {
            const on = i.items.filter(w => w.shows)
            if (!bench.arr.horizontal) {        // (one that stands at a side is laid down: its widgets next to each other, each in its squares)
                let at = 0
                const items = on.map(w => { const q = { id: w.id, pos: at, len: bench.squares(w.id) * bench.thick }; at += q.len; return q })
                if (on.length) out.push({ id: i.id, zone: i.zone, len: at, items: items })
                continue
            }
            const g = b.geo.islands[i.id]
            if (g && g.len > 0) out.push({ id: i.id, zone: i.zone, len: g.len, items: on.map(w => { const q = b.geo.items[w.id]; return q && q.len > 0 ? { id: w.id, pos: q.pos - g.pos, len: q.len } : null }).filter(q => q) })
        }
        return out
    }
    // how many squares a widget of a taskbar at the side is: what's long there (a column of icons) is taken apart in them, one after the other
    function squares(id) { const g = bench.bar && bench.bar.geo.items[id], n = g && bench.thick > 0 ? Math.round(g.len / bench.thick) : 1; return n > 2 ? n : 1 }
    readonly property var geo: Space.lay(bench.spans, bench.thick, bench.width, ui.d(16), ui.d(66))
    readonly property real high: bench.thick * bench.geo.k
    onGeoChanged: { islands.sync(Object.keys(bench.geo.islands)); widgets.sync(Object.keys(bench.geo.items)) }
    Component.onCompleted: { islands.sync(Object.keys(bench.geo.islands)); widgets.sync(Object.keys(bench.geo.items)) }
    KeyedList { id: islands }
    KeyedList { id: widgets }

    // a piece of the taskbar's stream: `rect` on the screen
    component Piece: ShaderEffectSource {
        property var rect: null
        readonly property Item from: { void bench.stage.pictures; return rect ? bench.stage.pictureOf("taskbar", bench.arr.window) : null }
        visible: !!from
        sourceItem: from ? from.picture : null
        sourceRect: from ? Qt.rect(rect.x - from.x, rect.y - from.y, rect.w, rect.h) : Qt.rect(0, 0, 0, 0)
        smooth: true
        live: true
    }
    component Ring: Rectangle {
        property bool on: false
        property bool lit: false
        anchors { fill: parent; margins: -bench.ui.d(5) }
        radius: bench.ui.d(17)
        color: "transparent"
        border { width: bench.ui.d(2.5); color: bench.ui.lens }
        opacity: on ? 1 : lit ? 0.45 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
    }

    Repeater {
        model: islands
        Press {
            id: isl
            required property string key
            readonly property var it: bench.arr.island(isl.key)
            property var g: ({ pos: 0, len: 0 })
            readonly property var gNow: bench.geo.islands[isl.key]
            onGNowChanged: if (gNow) g = gNow
            Component.onCompleted: if (gNow) g = gNow
            ui: bench.ui
            x: g.pos; width: g.len; height: bench.head + bench.high
            Behavior on x { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
            label: it ? it.name + ", an island" : ""
            line: "Its place, its look, and what's on it. Drag it to move it, or hold Enter."
            drags: true
            property real stopHead: bench.head      // (its widgets are below it, for the arrows)
            onPressed: bench.host.go(["taskbar", isl.key])
            readonly property var what: ({ kind: "island", id: isl.key, name: it ? it.name : "", symbol: "crop_7_5" })
            onLifted: at => { islands.keep = isl.key; bench.carry.lift(isl.what, bench, at) }
            grips: true
            onGripped: { islands.keep = isl.key; bench.carry.take(isl.what, bench) }
            onMoved: at => bench.carry.move(at)
            onDropped: at => { bench.carry.drop(at); islands.keep = "" }
            onKept: { bench.carry.cancel(); islands.keep = "" }
            opacity: gNow ? 1 : 0
            Label { x: bench.ui.d(4); ui: bench.ui; size: 15; weight: Font.DemiBold; dim: !(isl.lit || plate.on); text: isl.it ? isl.it.name : ""; width: Math.min(implicitWidth, isl.width + bench.ui.d(8)) }
            Item {
                id: plate
                readonly property bool on: bench.at[1] === isl.key && bench.at.length === 2
                y: bench.head
                width: parent.width; height: bench.high
                Rectangle { anchors.fill: parent; radius: bench.ui.d(14); visible: !bench.arr.horizontal; color: bench.ui.g1 }
                Piece { anchors.fill: parent; rect: bench.arr.horizontal ? bench.arr.islandRect(isl.key) : null }
                Ring { on: plate.on; lit: isl.lit }
            }
        }
    }
    Repeater {
        model: widgets
        Press {
            id: wid
            required property string key
            readonly property var it: bench.arr.things[wid.key]
            property var g: ({ pos: 0, len: 0 })
            readonly property var gNow: bench.geo.items[wid.key]
            onGNowChanged: if (gNow) g = gNow
            Component.onCompleted: if (gNow) g = gNow
            readonly property bool mine: !!bench.carry.held && bench.carry.held.kind === "item" && String(bench.carry.held.id) === wid.key
            ui: bench.ui
            x: g.pos; y: bench.head
            width: g.len; height: bench.high
            Behavior on x { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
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
            opacity: gNow ? 1 : 0
            Repeater {
                id: cells
                model: bench.arr.horizontal ? 0 : bench.squares(wid.key)
                Item {
                    id: cell
                    required property int index
                    x: index * width; width: wid.width / cells.count; height: wid.height
                    Piece {
                        readonly property var all: bench.arr.rectOf(wid.key)
                        readonly property real fit: rect ? Math.min(cell.width / rect.w, cell.height / rect.h) : 1
                        rect: all ? { x: all.x, y: all.y + cell.index * all.h / cells.count, w: all.w, h: all.h / cells.count } : null
                        anchors.centerIn: parent
                        width: rect ? rect.w * fit : 0; height: rect ? rect.h * fit : 0
                    }
                }
            }
            Rectangle { anchors { fill: parent; margins: bench.ui.d(3) } radius: bench.ui.d(12); color: C.alpha(bench.ui.ink, wid.mine ? 0.2 : 0.1); opacity: wid.lit && !bench.carry.held || wid.mine ? 1 : 0; Behavior on opacity { NumberAnimation { duration: Tokens.fast } } }
            Ring { anchors.margins: bench.ui.d(1); radius: bench.ui.d(13); on: bench.at[2] === wid.key }
        }
    }
    Label { visible: !!bench.bar && !islands.count; y: bench.head + bench.ui.d(20); ui: bench.ui; dim: true; text: "Nothing on it. Drag something here." }

    // where what's in hand from the shelf would go in
    property var into: null
    Rectangle {
        readonly property real where: {
            const p = bench.into, geo = bench.geo
            if (!p) return 0
            const row = bench.arr.islands.filter(i => i.zone === p.zone && geo.islands[i.id]), all = bench.arr.layout.zones[p.zone]
            if (p.kind === "into") {
                const isl = all[p.island], on = isl.items.filter(a => geo.items[a]), before = isl.items.slice(0, p.index).filter(a => geo.items[a]).pop()
                return before !== undefined ? geo.items[before].pos + geo.items[before].len : on.length ? geo.items[on[0]].pos : 0
            }
            const next = row[p.index], last = row[row.length - 1]
            return next ? geo.islands[next.id].pos - bench.ui.d(8) : last ? geo.islands[last.id].pos + geo.islands[last.id].len + bench.ui.d(8) : p.zone === "start" ? 0 : p.zone === "end" ? bench.width : bench.width / 2
        }
        x: where - width / 2; y: bench.head - bench.ui.d(6)
        width: bench.ui.d(4); height: bench.high + bench.ui.d(12)
        radius: width / 2
        color: bench.ui.lens
        visible: !!bench.into
        Behavior on x { enabled: !!bench.into; NumberAnimation { duration: Tokens.fast } }
    }

    Shelf {
        id: shelf
        y: bench.head + bench.high + bench.ui.d(26)
        width: bench.width
        ui: bench.ui; carry: bench.carry; taker: bench
        name: "Not on the taskbar"
        hint: "Drag one onto an island, or press it: it gets one of its own"
        more: "All of them"
        readonly property var whose: ({ atom: "Atom", module: "Add-on", button: "Button", kde: "KDE" })
        chips: bench.arr.away.map(w => ({ key: "away " + w.id, kind: "item", id: w.id, name: w.name, icon: w.icon, symbol: w.symbol, from: "Put away", line: "It comes back as it was. " + w.line }))
            .concat(bench.arr.more.map(w => ({ key: "new " + w.id, kind: "new", id: w.id, name: w.name, icon: w.icon, symbol: w.symbol, from: shelf.whose[w.group] || "", line: w.description || "" })))
        onChosen: q => { if (q.kind === "item") bench.arr.putBack(q.id); else bench.arr.add(q.id, null) }
        onAll: bench.host.go(["taskbar", "all"])
    }

    // ---- what's in hand (Carry.qml): over the bar it shows where it would be, off it it's put away ----
    function lifted(what) { bench.arr.lift() }
    // one of them in hand, from a button of its sheet: "island" or "item"
    function pick(kind, id) {
        const it = kind === "island" ? bench.arr.island(id) : bench.arr.things[id]
        if (!it) return
        if (kind === "island") islands.keep = id; else widgets.keep = String(id)
        bench.carry.take({ kind: kind, id: id, name: it.name, icon: it.icon || "", symbol: it.symbol || "crop_7_5" }, bench)
    }
    function takes(at) { const p = bench.mapFromItem(null, at.x, at.y); return p.y > -bench.ui.d(40) && p.y < bench.head + bench.high + bench.ui.d(18) && p.x > 0 && p.x < bench.width }
    function over(what, at) {
        const p = bench.mapFromItem(null, at.x, at.y), arr = bench.arr
        const on = p.y > -bench.ui.d(40) && p.y < bench.head + bench.high + bench.ui.d(18)
        bench.into = null
        if (what.kind === "new") {
            bench.into = on ? E.itemPlaceAt(arr.layout, -1, bench.geo, p.x, bench.width) : null
            return on ? "Let go to put it there." : "Over the taskbar it finds its place."
        }
        if (!on) {
            const off = p.y >= bench.head + bench.high
            arr.show(!off ? arr.from : what.kind === "island" ? E.removeIsland(arr.from, what.id) : L.insert(arr.from, what.id, { stash: true }))
            return off ? "Let go to put " + (what.kind === "island" ? "them" : "it") + " away, settings and all." : "Let go and it stays where it was."
        }
        if (what.kind === "island") arr.show(arr.island(what.id) ? E.putIsland(arr.layout, what.id, E.islandPlaceAt(arr.layout, what.id, bench.geo, p.x, bench.width)) : arr.from)
        else { const to = E.itemPlaceAt(arr.layout, what.id, bench.geo, p.x, bench.width); if (to) arr.show(E.putItem(arr.layout, what.id, to)) }
        return "Let go to leave it there."
    }
    // with the keys: a place along, and down off the bar (up again: back where it was)
    function step(what, dx, dy) {
        const arr = bench.arr, isl = what.kind === "island", on = isl ? !!arr.island(what.id) : !!arr.islandOf(what.id)
        if (dy > 0 && on) arr.show(isl ? E.removeIsland(arr.layout, what.id) : L.insert(arr.layout, what.id, { stash: true }))
        else if (dy < 0 && !on) arr.show(arr.from)
        else if (dx && on) arr.show(isl ? E.putIsland(arr.layout, what.id, E.stepIsland(arr.layout, what.id, E.islandPlace(arr.layout, what.id), dx))
                                        : E.putItem(arr.layout, what.id, E.stepItem(arr.layout, what.id, E.itemPlace(arr.layout, what.id), dx)))
        return (isl ? arr.island(what.id) : arr.islandOf(what.id)) ? what.name + " is in hand. Down takes it off the taskbar." : "Enter puts it away, settings and all. Up brings it back."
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
