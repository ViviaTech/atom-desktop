import QtQuick
import QtTest
import "../../plasmoids/com.viviatech.glimpse/contents/ui"

// What's laid out as at the top edge, shown at another one (EdgeFrame), and what in it stays the right way up (Upright).
TestCase {
    name: "EdgeFrame"
    when: windowShown
    width: 400; height: 300; visible: true

    Component {
        id: made
        Item {
            property alias frame: frame
            property alias mark: mark
            property alias up: up
            property alias word: word
            EdgeFrame {
                id: frame
                Item { id: mark; x: 30; y: 5; width: 40; height: 10 }                       // 30 along the edge, 5 in from it
                Upright { id: up; edge: frame.edge; x: 100; y: 20; wide: 60; high: 24; Item { id: word; width: 60; height: 24 } }
            }
        }
    }
    function at(it, host) { const r = it.mapToItem(host, Qt.rect(0, 0, it.width, it.height)); return [r.x, r.y, r.width, r.height].map(Math.round) }

    function test_every_edge_data() {
        return [        // (a window 200 x 80 along the top and the bottom, 80 x 200 along the sides)
            { tag: "top", w: 200, h: 80, mark: [30, 5, 40, 10], word: [100, 20, 60, 24] },
            { tag: "bottom", w: 200, h: 80, mark: [30, 65, 40, 10], word: [100, 36, 60, 24] },
            { tag: "left", w: 80, h: 200, mark: [5, 30, 10, 40], word: [20, 100, 60, 24] },
            { tag: "right", w: 80, h: 200, mark: [65, 30, 10, 40], word: [0, 100, 60, 24] }]
    }
    function test_every_edge(d) {
        const it = createTemporaryObject(made, this, { width: d.w, height: d.h })
        it.frame.edge = d.tag
        compare([it.frame.width, it.frame.height], [200, 80])
        compare(at(it.mark, it), d.mark)
        compare(at(it.word, it), d.word)
        // it isn't mirrored: its left is on the left, its top at the top
        const a = it.word.mapToItem(it, 0, 0), b = it.word.mapToItem(it, 60, 24)
        verify(b.x > a.x && b.y > a.y, d.tag)
    }
}
