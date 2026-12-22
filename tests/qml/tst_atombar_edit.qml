import QtQuick
import QtTest
import "../../qml/AtomBar/model.js" as M
import "../../qml/AtomBar/editor/edit.js" as E

// The taskbar editor's moves (qml/AtomBar/editor/edit.js): places for widgets and islands, putting them there, and
// reading a point along the bar. Run by tests/test_atombar.py with qmltestrunner.
TestCase {
    name: "AtomBarEdit"

    function bar() {
        return M.normalize({ zones: {
            start: [{ id: "launcher", items: [1], props: { role: "jewel" } }, { id: "pins", items: [2] }],
            center: [],
            end: [{ id: "meters", items: [4, 5], props: {} }, { id: "clock", items: [6] }] },
            stash: [3] })
    }
    function items(l, z) { return l.zones[z].map(i => i.items) }
    function ids(l, z) { return l.zones[z].map(i => i.id) }
    // a bar 1000 px long: launcher 0-40, pins 56-156, meters 700-800 (4: 700-750, 5: 750-800), clock 816-1000
    function geo() {
        return { islands: { launcher: { pos: 0, len: 40 }, pins: { pos: 56, len: 100 }, meters: { pos: 700, len: 100 },
                            clock: { pos: 816, len: 184 } },
                 items: { 1: { pos: 0, len: 40 }, 2: { pos: 56, len: 100 }, 4: { pos: 700, len: 50 }, 5: { pos: 750, len: 50 },
                          6: { pos: 816, len: 184 } } }
    }

    function test_places_run_along_the_bar() {
        const all = E.itemPlaces(bar(), 5)
        // start: new0, launcher(0,1), new1, pins(0,1), new2; centre: new0; end: new0, meters(0,1) [4 alone], new1, clock(0,1), new2
        compare(all.length, 7 + 1 + 7)
        compare(all[0], { zone: "start", kind: "new", index: 0 })
        compare(all[1], { zone: "start", kind: "into", island: 0, index: 0 })
        verify(all.some(p => p.zone === "center" && p.kind === "new" && p.index === 0))
    }

    function test_where_a_widget_is() {
        compare(E.itemPlace(bar(), 5), { zone: "end", kind: "into", island: 0, index: 1 })
        compare(E.itemPlace(bar(), 1), { zone: "start", kind: "new", index: 0 })        // alone: its island's place
        compare(E.itemPlace(bar(), 3), null)                                             // stashed
    }

    function test_putting_a_widget_back_where_it_is_changes_nothing() {
        for (const a of [1, 2, 4, 5, 6])
            compare(M.stringify(E.putItem(bar(), a, E.itemPlace(bar(), a))), M.stringify(bar()))
    }

    function test_a_lone_widget_moves_with_its_island() {
        const l = E.putItem(bar(), 1, { zone: "end", kind: "new", index: 2 })
        compare(ids(l, "end"), ["meters", "clock", "launcher"])
        compare(l.zones.end[2].props, { role: "jewel" })                  // still the jewel
        compare(ids(l, "start"), ["pins"])
    }

    function test_a_widget_joins_an_island_or_opens_one() {
        let l = E.putItem(bar(), 6, { zone: "start", kind: "into", island: 1, index: 0 })
        compare(items(l, "start"), [[1], [6, 2]])
        compare(ids(l, "end"), ["meters"])                                   // its island closed
        l = E.putItem(bar(), 5, { zone: "center", kind: "new", index: 0 })
        compare(items(l, "center"), [[5]])
        compare(items(l, "end"), [[4], [6]])
        verify(l.zones.center[0].id !== "meters")
    }

    function test_a_new_widget_comes_in() {
        const l = E.putItem(bar(), 9, { zone: "end", kind: "into", island: 1, index: 0 })
        compare(items(l, "end"), [[4, 5], [9, 6]])
    }

    function test_stepping_walks_the_places() {
        const l = bar()
        const here = E.itemPlace(l, 2)                    // the pins, alone: start, new island 1
        compare(E.stepItem(l, 2, here, 1), { zone: "center", kind: "new", index: 0 })
        const p = E.stepItem(l, 2, here, -1)
        compare(p, { zone: "start", kind: "into", island: 0, index: 1 })   // into the launcher's island, at its end
    }

    function test_islands_move_whole() {
        const l = bar()
        compare(E.islandPlace(l, "meters"), { zone: "end", index: 0 })
        const m = E.putIsland(l, "meters", { zone: "center", index: 0 })
        compare(items(m, "center"), [[4, 5]])
        compare(ids(m, "end"), ["clock"])
        compare(E.islandPlaces(l, "meters").length, 3 + 1 + 2)
        compare(E.stepIsland(l, "clock", E.islandPlace(l, "clock"), -1), { zone: "end", index: 0 })
        const r = E.removeIsland(l, "meters")
        compare(ids(r, "end"), ["clock"])
        compare(r.stash, [3, 4, 5])
    }

    function test_split() {
        const l = E.splitItem(bar(), 4)
        compare(items(l, "end"), [[5], [4], [6]])
        compare(M.stringify(E.splitItem(bar(), 6)), M.stringify(bar()))     // alone already
    }

    function test_a_point_along_the_bar() {
        const l = bar(), g = geo()
        // over its own island: where it is
        compare(E.itemPlaceAt(l, 4, g, 720, 1000), E.itemPlace(l, 4))
        // over meters, past widget 5's middle: after it
        compare(E.itemPlaceAt(l, 4, g, 790, 1000), { zone: "end", kind: "into", island: 0, index: 1 })
        // over the clock's island: into it
        compare(E.itemPlaceAt(l, 4, g, 900, 1000).island, 1)
        // in the middle of the empty centre: a centre island
        compare(E.itemPlaceAt(l, 6, g, 500, 1000), { zone: "center", kind: "new", index: 0 })
        // just after the pins: a new island at the start zone's end
        compare(E.itemPlaceAt(l, 6, g, 200, 1000), { zone: "start", kind: "new", index: 2 })
        // the gap between the launcher and the pins
        compare(E.itemPlaceAt(l, 6, g, 48, 1000), { zone: "start", kind: "new", index: 1 })
        // islands
        compare(E.islandPlaceAt(l, "clock", g, 500, 1000), { zone: "center", index: 0 })
        compare(E.islandPlaceAt(l, "clock", g, 900, 1000), { zone: "end", index: 1 })
        compare(E.islandPlaceAt(l, "launcher", g, 200, 1000), { zone: "start", index: 1 })
    }

    function test_dragging_the_edge() {
        compare(E.sizeAt(60.4, 52), { px: 60, own: false })
        compare(E.sizeAt(54.6, 52), { px: 52, own: true })          // near the screen's own size: that
        compare(E.sizeAt(54.6, 0), { px: 55, own: false })
        compare(E.sizeAt(3, 52).px, 24)
        compare(E.sizeAt(900, 52).px, 160)
    }

    function test_dragging_an_end() {
        const fill = { lengthMode: "fill", alignment: "center" }
        // a bar that fills: its other end stays in its corner
        let l = E.lengthAt(fill, 0, 1000, 1000, "end", 700)
        compare([l.start, l.end], [0, 700])
        compare(l.values, { lengthMode: "custom", alignment: "left", minimumLength: 700, maximumLength: 700, length: 700, offset: 0 })
        l = E.lengthAt(fill, 0, 1000, 1000, "start", 300)
        compare([l.start, l.end, l.values.alignment, l.values.offset, l.values.length], [300, 1000, "right", 0, 700])
        // from the left with an offset: the end changes its length, the start its offset too
        const left = { lengthMode: "custom", alignment: "left" }
        l = E.lengthAt(left, 100, 600, 1000, "end", 800)
        compare([l.values.offset, l.values.length], [100, 700])
        l = E.lengthAt(left, 100, 600, 1000, "start", 5)            // near the corner: in it
        compare([l.values.offset, l.values.length], [0, 600])
        // from the right, the offset is from the right
        l = E.lengthAt({ lengthMode: "custom", alignment: "right" }, 400, 900, 1000, "end", 950)
        compare([l.values.offset, l.values.length], [50, 550])
        // centred: both ways, its offset left alone
        l = E.lengthAt({ lengthMode: "custom", alignment: "center" }, 300, 700, 1000, "end", 800)
        compare([l.start, l.end, l.values.length, "offset" in l.values], [200, 800, 600, false])
        // end to end fills; never shorter than a fifth of the edge
        compare(E.lengthAt(left, 0, 600, 1000, "end", 998).values, { lengthMode: "fill", offset: 0 })
        compare(E.lengthAt(left, 0, 600, 1000, "end", 20).values.length, 200)
    }

    function test_a_change_of_style() {
        const drawer = { lengthMode: "fit", hiding: "dodgewindows" }, full = { lengthMode: "fill", opacity: "opaque" }
        compare(E.styleWindow({}, drawer), drawer)
        compare(E.styleWindow(drawer, full), { lengthMode: "fill", hiding: "none", opacity: "opaque" })
        compare(E.styleWindow(full, undefined), { lengthMode: "fill", opacity: "adaptive" })
    }

    function test_which_arrangement() {
        const w = { 1: "launcher", 2: "pins", 3: "clock" }
        const isl = (id, widgets) => ({ id: id, widgets: widgets, props: {} })
        const all = [{ id: "a", template: { zones: { start: [isl("launcher", ["launcher"]), isl("pins", ["pins"])], center: [], end: [isl("clock", ["clock"])] } } },
                     { id: "b", template: { zones: { start: [isl("launcher", ["launcher"])], center: [isl("pins", ["pins"])], end: [isl("clock", ["clock"])] } } }]
        const l = { zones: { start: [{ id: "launcher", items: [1] }], center: [{ id: "i7", items: [2] }], end: [{ id: "clock", items: [3] }] }, stash: [9] }
        compare(E.arrangementOf(l, all, id => w[id]), "b")
        l.zones.start.push(l.zones.center.pop())
        compare(E.arrangementOf(l, all, id => w[id]), "a")
        l.zones.start.push(l.zones.end.pop())
        compare(E.arrangementOf(l, all, id => w[id]), "")
        compare(E.arrangementOf(l, undefined, id => w[id]), "")
    }

    function test_names() {
        const l = bar()
        compare(E.islandName(l.zones.start[0], {}), "Launcher")
        compare(E.islandName({ id: "i3", items: [7, 8] }, { 7: "Weather" }), "Weather +1")
        compare(E.islandName({ id: "i3", items: [7] }, {}), "i3")
    }
}
