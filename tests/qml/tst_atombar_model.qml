import QtQuick
import QtTest
import "../../qml/AtomBar/model.js" as M

// The Atom Bar's structure (qml/AtomBar/model.js): zones -> islands -> items + the stash, as pure functions.
// Run by tests/test_atombar.py with qmltestrunner.
TestCase {
    name: "AtomBarModel"

    function bar() {
        return M.normalize({ zones: {
            start: [{ id: "launcher", items: [1], props: { role: "jewel" } }, { id: "pins", items: [2] }],
            center: [],
            end: [{ id: "meters", items: [4, 5], props: {} }, { id: "clock", items: [6] }] },
            stash: [3] })
    }
    function ids(l, z) { return l.zones[z].map(i => i.id) }
    function items(l, z) { return l.zones[z].map(i => i.items) }

    function test_normalize_cleans_what_it_gets() {
        const l = M.normalize({ zones: {
            start: [{ id: "a", items: [1, "2", 2, -3, "x"] }, { id: "a", items: [4] }, { items: [] }, null],
            end: [{ items: [1, 5], props: [1] }],
            bogus: [{ items: [9] }] },
            stash: [5, 6, 6] })
        compare(items(l, "start"), [[1, 2], [4]])                // ints only, each applet once, empty islands gone
        compare(items(l, "end"), [[5]])                          // 1 was taken first
        compare(l.zones.end[0].props, {})                        // props must be an object
        compare(l.stash, [6])
        compare(ids(l, "start")[0], "a")
        verify(ids(l, "start")[1] !== "a")                       // a taken id gets a fresh one
        verify(ids(l, "end")[0] !== "")
        compare(l.version, 1)
    }

    function test_normalize_keeps_unknown_keys() {
        const l = M.normalize({ zones: { start: [{ id: "a", items: [1], props: { wild: { deep: true } }, extra: 7 }] } })
        compare(l.zones.start[0].props.wild.deep, true)
        compare(l.zones.start[0].extra, 7)
    }

    function test_parse() {
        compare(M.parse(""), null)
        compare(M.parse("{oops"), null)
        compare(M.parse("[1,2]"), null)
        compare(M.parse(M.stringify(bar())), bar())
    }

    function test_flat_is_kdes_applet_order() {
        compare(M.flat(bar()), [1, 2, 4, 5, 6, 3])
    }

    function test_locate() {
        compare(M.locate(bar(), 5), { zone: "end", island: 0, index: 1 })
        compare(M.locate(bar(), 3), { stash: true, index: 0 })
        compare(M.locate(bar(), 99), null)
    }

    function test_pure() {
        const l = bar(), before = M.stringify(l)
        M.insert(l, 2, { zone: "end", island: 0, index: 0 })
        M.remove(l, 1)
        M.reorder(l, [6, 5, 4])
        M.moveIsland(l, "clock", "start", 0)
        compare(M.stringify(l), before)
    }

    function test_remove_closes_empty_islands() {
        const l = M.remove(bar(), 2)
        compare(ids(l, "start"), ["launcher"])
        compare(M.remove(bar(), 3).stash, [])
    }

    function test_insert_into_an_island() {
        const l = M.insert(bar(), 2, { zone: "end", island: 0, index: 1 })
        compare(ids(l, "start"), ["launcher"])                   // pins emptied: gone
        compare(items(l, "end"), [[4, 2, 5], [6]])
    }

    function test_insert_later_in_its_own_island() {
        let l = M.insert(bar(), 4, { zone: "end", island: 0, index: 2 })      // past 5: lands after it
        compare(items(l, "end"), [[5, 4], [6]])
        l = M.insert(bar(), 5, { zone: "end", island: 0, index: 0 })
        compare(items(l, "end"), [[5, 4], [6]])
    }

    function test_insert_after_its_island_closed() {
        // the launcher's island (0) holds only applet 1: once it leaves, the islands after it move down one
        let l = M.insert(bar(), 1, { zone: "start", island: 1, index: 0 })    // launcher's only applet into pins
        compare(items(l, "start"), [[1, 2]])
        l = M.insert(bar(), 1, { zone: "start", island: 2 })                  // past the end: a new last island
        compare(items(l, "start"), [[2], [1]])
    }

    function test_noop_moves_keep_the_island() {
        const l = bar()
        compare(M.insert(l, 6, { zone: "end", island: 1, index: 0 }), l)      // its own island
        compare(M.insert(l, 6, { zone: "end", newIsland: 1 }), l)             // a new island where it stands
        compare(M.insert(l, 6, { zone: "end", newIsland: 2 }), l)             // ...or right after it
    }

    function test_insert_new_island() {
        let l = M.insert(bar(), 5, { zone: "center", newIsland: 0, props: { shape: "pill" } })
        compare(items(l, "center"), [[5]])
        compare(l.zones.center[0].props, { shape: "pill" })
        compare(items(l, "end"), [[4], [6]])
        l = M.insert(bar(), 1, { zone: "start", newIsland: 2 })               // its island closes first
        compare(items(l, "start"), [[2], [1]])
        l = M.insert(bar(), 77)                                               // a new applet, nowhere said
        compare(items(l, "start"), [[1], [2], [77]])
    }

    function test_stash_and_back() {
        let l = M.insert(bar(), 6, { stash: true })
        compare(l.stash, [3, 6])
        compare(ids(l, "end"), ["meters"])
        l = M.insert(l, 3, { zone: "end", island: 0, index: 0 })
        compare(items(l, "end"), [[3, 4, 5]])
        compare(l.stash, [6])
    }

    function test_reconcile() {
        let r = M.reconcile(bar(), [1, 2, 3, 4, 5, 6])
        compare(r.changed, false)
        r = M.reconcile(bar(), [1, 2, 4, 6, 8, 7])
        compare(r.changed, true)
        compare(items(r.layout, "end"), [[4], [6]])
        compare(r.layout.stash, [])
        compare(items(r.layout, "start"), [[1], [2], [8, 7]])                 // new ones: one island, in order
    }

    function test_from_order() {
        const l = M.fromOrder(["3", "1", "9", "2"], [1, 2, 3, 4])
        compare(items(l, "start"), [[3, 1, 2], [4]])
        compare(M.fromOrder("", []).zones.start, [])
    }

    function test_reorder_keeps_islands() {
        const l = M.reorder(bar(), [6, 5, 2, 4, 1])
        compare(items(l, "end"), [[6], [5, 4]])
        compare(items(l, "start"), [[2], [1]])
        compare(ids(l, "end"), ["clock", "meters"])
        compare(M.reorder(bar(), []), bar())                                  // nothing named: nothing moves
    }

    function test_move_island() {
        let l = M.moveIsland(bar(), "clock", "start", 0)
        compare(ids(l, "start"), ["clock", "launcher", "pins"])
        compare(ids(l, "end"), ["meters"])
        l = M.moveIsland(bar(), "launcher", "start", 2)                       // after pins
        compare(ids(l, "start"), ["pins", "launcher"])
        compare(l.zones.start[1].props, { role: "jewel" })
        compare(M.moveIsland(bar(), "nope", "end", 0), bar())
    }

    function test_island_props() {
        const l = M.setIslandProps(bar(), "launcher", { glow: 2 })
        compare(l.zones.start[0].props, { role: "jewel", glow: 2 })
    }
}
