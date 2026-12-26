import QtQuick
import Atom
import Rice
import "spots.js" as Spots

// The desktop under its picture: what could be on it, to press or to drag onto the picture. A widget that stands there is picked up in the
// picture itself (Stage): it goes with the pointer, in line with the edges, the middle and the others; dropped down here, it's off.
Item {
    id: bench
    required property Ui ui
    required property Here c
    required property var host                  // the page
    required property Stage stage
    required property Carry carry
    height: shelf.y + shelf.height
    readonly property real w: bench.stage.there.w
    readonly property real h: bench.stage.there.h
    readonly property var boxes: { const out = {}; for (const e of (bench.c.stand || {}).widgets || []) if (e.box) out[e.id] = e.box; return out }

    Shelf {
        id: shelf
        width: bench.width
        ui: bench.ui; carry: bench.carry; taker: bench
        name: "More for the desktop"
        hint: "Drag one onto the picture, or press it: it finds a calm spot"
        chips: bench.c.things("widget").map(t => ({ key: "new " + t.key, kind: "new", id: t.key, name: t.name, icon: "", symbol: t.icon || "widgets", from: (bench.c.module(t.addon) || {}).own ? "" : "Add-on", line: t.line || "" }))
        onChosen: q => bench.host.run("addWidget", q.id)
    }

    // (the keys come to each in the picture)
    Repeater {
        model: KeyedList { id: standing }
        Item {
            id: one
            required property string key
            readonly property var box: bench.boxes[one.key] || null
            readonly property var a: one.box ? bench.stage.spotOn("desktop", one.box.x, one.box.y) : null
            readonly property var b: one.box ? bench.stage.spotOn("desktop", one.box.x + one.box.w, one.box.y + one.box.h) : null
            readonly property var held: bench.stage.held && bench.stage.held.part === one.key ? bench.stage.held : null
            readonly property point at: { void bench.y; return one.a ? bench.mapFromItem(null, one.a.x, one.a.y) : Qt.point(0, 0) }
            x: at.x + (held ? held.dx * bench.stage.k : 0); y: at.y + (held ? held.dy * bench.stage.k : 0)
            width: a && b ? b.x - a.x : 0; height: a && b ? b.y - a.y : 0
            property bool focusStop: !!a && bench.enabled
            property int stopCol: 0
            property string stopKind: "button"
            readonly property string stopLabel: (bench.c.widgets.find(w => w.id === one.key) || { name: "" }).name
            property string line: "Its settings. Hold Enter to move it."
            property real radius: bench.ui.d(12)
            property bool grips: true
            function activate() { bench.host.go(["desktop", one.key]) }
            function grip() { bench.carry.take({ kind: "widget", id: one.key, name: one.stopLabel, bare: true }, bench) }
            Accessible.role: Accessible.Button
            Accessible.name: one.stopLabel
            Accessible.description: one.line
            Accessible.onPressAction: one.activate()
        }
    }
    onBoxesChanged: standing.sync(Object.keys(bench.boxes))

    // ---- what's in hand (Carry.qml) ----
    property var grip: null                     // { x, y }: where on it the pointer has it
    property var box: null                      // where it is now
    property bool off: false                    // under the picture
    function lifted(what) {
        const u = Spots.unit(bench.w, bench.h), b = bench.boxes[what.id]
        bench.box = what.kind === "new" || !b ? { x: 0, y: 0, w: (what.id === "clock" ? 470 : 330) * u, h: 150 * u } : b
        bench.grip = what.far ? { x: bench.box.w / 2, y: bench.box.h / 2 } : null
    }
    // from its sheet: the arrows move it, or the pointer once it's on the picture
    function pick(id) { const w = bench.c.widgets.find(x => x.id === id); if (w) bench.carry.take({ kind: "widget", id: id, name: w.name, bare: true, far: true }, bench) }
    function takes(at) { const p = bench.stage.spotAt("desktop", at.x, at.y); return !!p && p.x > 0 && p.y > 0 && p.x < bench.w && p.y < bench.h }
    function over(what, at) {
        const p = bench.stage.spotAt("desktop", at.x, at.y), b = bench.box, fresh = what.kind === "new"
        if (!p) return ""
        if (!bench.grip) bench.grip = fresh ? { x: b.w / 2, y: b.h / 2 } : { x: p.x - b.x, y: p.y - b.y }
        bench.off = p.y > bench.h + 20
        const others = Object.keys(bench.boxes).filter(id => fresh || id !== what.id).map(id => bench.boxes[id])
        const to = Spots.put(b, p.x - bench.grip.x, p.y - bench.grip.y, others, bench.w, bench.h, bench.ui.d(9) / Math.max(0.2, bench.stage.k))
        bench.box = { x: to.x, y: to.y, w: b.w, h: b.h }
        bench.stage.lines = bench.off ? [] : to.lines
        if (fresh) bench.stage.ghost = bench.off ? null : bench.box
        else bench.stage.carry(what.id, bench.boxes[what.id] || b, bench.box, bench.off)
        return bench.off ? (fresh ? "Over the picture it finds its place." : "Let go to take it off the desktop. What you set of it is kept.") : "Let go to " + (fresh ? "put it there." : "leave it there.")
    }
    // with the keys: a finger's width at a time, or a hair's
    function step(what, dx, dy, fine) {
        const u = Spots.unit(bench.w, bench.h), by = (fine ? 2 : 24) * u, b = bench.box
        const to = Spots.put(b, b.x + dx * by, b.y + dy * by, [], bench.w, bench.h, 0)
        bench.box = { x: to.x, y: to.y, w: b.w, h: b.h }
        bench.stage.carry(what.id, bench.boxes[what.id] || b, bench.box, false)
        return what.name + " is in hand. Shift with the arrows moves it a little at a time."
    }
    function drop(what, at) {
        if (at) bench.over(what, at)
        const spot = Spots.spot(bench.box, bench.w, bench.h), off = bench.off
        bench.stage.lines = []
        bench.stage.ghost = null
        bench.off = false
        if (what.kind === "new") { if (!off) bench.host.run("addWidget", what.id, spot); return }
        if (off) { bench.stage.letGo(true); bench.host.run("removeWidget", what.id); return }
        Shell.dropped = what.id
        bench.stage.letGo(false)
        bench.c.set("desk." + what.id + ".place", spot)
        if (at) bench.host.go(["desktop", what.id])
    }
    function back(what) { bench.stage.lines = []; bench.stage.ghost = null; bench.off = false; bench.stage.letGo(true) }
}
