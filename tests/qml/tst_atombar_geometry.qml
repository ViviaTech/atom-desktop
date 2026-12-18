import QtQuick
import QtTest
import "../../qml/AtomBar/geometry.js" as G

// Where islands and items sit along an Atom Bar (qml/AtomBar/geometry.js). Run by tests/test_atombar.py.
TestCase {
    name: "AtomBarGeometry"

    function it(id, pref, extra) { return Object.assign({ id: id, min: 0, pref: pref, max: 0 }, extra || {}) }
    readonly property var metrics: ({ padAlong: 4, itemSpacing: 2, islandGap: 16, zoneGap: 20 })

    function test_item_length() {
        compare(G.itemLength(it(1, 30)), 30)
        compare(G.itemLength({ id: 1, min: 20, pref: 0, max: 0 }), 20)        // no pref: min
        compare(G.itemLength({ id: 1, min: 20, pref: 10, max: 0 }), 20)       // never under min
        compare(G.itemLength({ id: 1, min: 0, pref: 50, max: 40 }), 40)       // never over max
        compare(G.itemLength(it(1, 30, { visible: false })), 0)
    }

    function test_start_and_end() {
        const r = G.place({ length: 1000, metrics: metrics, zones: {
            start: [{ id: "a", items: [it(1, 30), it(2, 40)] }, { id: "b", items: [it(3, 50)] }],
            end: [{ id: "c", items: [it(4, 60)] }] } })
        compare(r.islands.a, { pos: 0, len: 4 + 30 + 2 + 40 + 4, zone: "start" })
        compare(r.items[1], { pos: 4, len: 30 })
        compare(r.items[2], { pos: 36, len: 40 })
        compare(r.islands.b.pos, 80 + 16)
        compare(r.islands.c, { pos: 1000 - 68, len: 68, zone: "end" })
        compare(r.items[4].pos, 1000 - 64)
        compare(r.natural, 80 + 16 + 58 + 20 + 68)
        verify(r.fits)
    }

    function test_center_is_centred_and_pushed_aside() {
        let r = G.place({ length: 1000, metrics: metrics, zones: { center: [{ id: "m", items: [it(1, 92)] }] } })
        compare(r.islands.m.pos, (1000 - 100) / 2)
        // a long start zone pushes the centre right, never over it
        r = G.place({ length: 1000, metrics: metrics, zones: {
            start: [{ id: "s", items: [it(1, 492)] }], center: [{ id: "m", items: [it(2, 92)] }] } })
        compare(r.islands.m.pos, 500 + 20)
    }

    function test_hidden_items_take_no_room() {
        const r = G.place({ length: 500, metrics: metrics, zones: {
            start: [{ id: "a", items: [it(1, 30), it(2, 40, { visible: false }), it(3, 10)] },
                    { id: "gone", items: [it(4, 40, { visible: false })] },
                    { id: "b", items: [it(5, 20)] }] } })
        compare(r.islands.a.len, 4 + 30 + 2 + 10 + 4)                         // one spacing, not two
        compare(r.items[3].pos, 4 + 30 + 2)
        compare(r.islands.gone.len, 0)
        compare(r.islands.b.pos, 50 + 16)                                     // no gap for the empty island
    }

    function test_fill_items_share_what_is_left() {
        const r = G.place({ length: 400, metrics: metrics, zones: {
            start: [{ id: "a", items: [it(1, 20), it(2, 0, { fill: true })] }],
            end: [{ id: "b", items: [it(3, 0, { fill: true, max: 30 }), it(4, 20)] }] } })
        // natural: a = 4+20+2+0+4 = 30, b = 4+0+2+20+4 = 30, + zoneGap 20 = 80; left 320; item 3 takes 30
        compare(r.natural, 80)
        compare(r.items[3].len, 30)
        compare(r.items[2].len, 290)
        compare(r.islands.a.len + r.islands.b.len + 20, 400)
    }

    function test_rtl_mirrors() {
        const r = G.place({ length: 1000, rtl: true, metrics: metrics, zones: { start: [{ id: "a", items: [it(1, 30)] }] } })
        compare(r.islands.a.pos, 1000 - 38)
        compare(r.items[1].pos, 1000 - 4 - 30)
    }

    function test_does_not_fit() {
        const r = G.place({ length: 100, metrics: metrics, zones: { start: [{ id: "a", items: [it(1, 300)] }] } })
        verify(!r.fits)
        compare(r.natural, 308)
    }
}
