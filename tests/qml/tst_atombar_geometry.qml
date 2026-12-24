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

    function test_fit_step() {
        // 1000 long: a widget with riceFit [500, 400, 300], another at its natural 300, one that fills (at its min 100)
        const spec = { length: 1000, metrics: metrics, zones: {
            start: [{ id: "a", items: [it(1, 0, { min: 0 }), it(2, 300)] }],
            end: [{ id: "b", items: [it(3, 0, { min: 100, fill: true })] }] } }
        const fits = id => id === 1 ? [500, 400, 300] : null
        // natural at step k: 4 + w + 2 + 300 + 4, gap 20, 4 + 100 + 4
        let r = G.fitStep(spec, fits)
        compare(r.needs, [938, 838, 738, 738, 738])
        compare(r.step, 0)
        spec.length = 900
        compare(G.fitStep(spec, fits).step, 1)
        spec.length = 700
        compare(G.fitStep(spec, fits).step, 4)                                   // nothing fits: the last step
        compare(G.fitStep(spec, id => id === 1 ? [] : null).needs[0], 4 + 300 + 4 + 20 + 108)   // an empty list: nothing
        spec.zones.start[0].items[0].visible = false
        spec.length = 500
        compare(G.fitStep(spec, fits).step, 0)                                   // a hidden widget counts for nothing
    }

    function test_squeeze() {
        compare(G.squeeze(1000, 900, 1), 1)                 // it fits: whole
        compare(G.squeeze(1000, 1000.4, 1), 1)              // (as near as fitStep takes it)
        compare(G.squeeze(1000, 1250, 1), 0.8)
        compare(G.squeeze(1000, 5000, 1), 0.6)              // never too small to use
        compare(G.squeeze(0, 1250, 1), 1)                   // not laid out yet
        compare(G.squeeze(1000, 995, 0.8), 0.8)             // no nibbling back
        compare(G.squeeze(1000, 700, 0.8), 1)               // room again
        // a bar whose needs are part fixed (gaps), part drawn: it settles, on something that fits, and stays there
        for (const [length, fixed, drawn] of [[1000, 100, 1100], [800, 60, 1000], [1000, 300, 760]]) {
            let s = 1, moves = 0
            for (let i = 0; i < 20; i++) {
                const n = G.squeeze(length, fixed + drawn * s, s)
                if (n !== s) moves++
                s = n
            }
            verify(fixed + drawn * s <= length + 0.5, length + ": fits at " + s)
            verify(fixed + drawn * s > length * 0.96, length + ": no smaller than it must (" + s + ")")
            verify(moves <= 6, length + ": settles (" + moves + ")")
            compare(G.squeeze(length, fixed + drawn * s, s), s)
        }
    }

    function test_short_of_room_items_shrink_to_their_minimum() {
        // 4 + 100 + 2 + 50 + 4 = 160 natural; item 1 may go down to 40 (slack 60), item 2 to 30 (slack 20)
        const zones = { start: [{ id: "a", items: [it(1, 100, { min: 40 }), it(2, 50, { min: 30 })] }] }
        let r = G.place({ length: 120, metrics: metrics, zones: zones })      // 40 short: 3/4 from 1, 1/4 from 2
        compare(r.natural, 160)
        compare(r.fits, false)
        compare(r.items[1].len, 70)
        compare(r.items[2].len, 40)
        compare(r.islands.a.len, 120)
        r = G.place({ length: 50, metrics: metrics, zones: zones })           // more than they can give: at their minimum
        compare(r.items[1].len, 40)
        compare(r.items[2].len, 30)
    }

    function test_an_island_pad_wins_over_the_style() {
        // padAlong 4 by default; island "b" pads 10: 10 + 50 + 10
        const zones = { start: [{ id: "a", items: [it(1, 50)] }, { id: "b", pad: 10, items: [it(2, 50)] }] }
        const r = G.place({ length: 400, metrics: metrics, zones: zones })
        compare(r.islands.a.len, 58)
        compare(r.islands.b.len, 70)
        compare(r.items[2].pos, r.islands.b.pos + 10)
        compare(G.fitStep({ length: 400, metrics: metrics, zones: zones }, () => null).needs[0], r.natural)
    }
}
