import QtQuick
import QtTest
import "../../qml/Atom/drawer.js" as Drawer

// Where the app drawer stands (qml/Atom/drawer.js): never on an edge with a taskbar, and what it takes of its screen.
TestCase {
    name: "Drawer"
    readonly property var second: ({ virtualX: 1920, virtualY: 100, width: 1600, height: 900 })

    function test_it_goes_where_it_was_asked_to() {
        for (const e of ["top", "bottom", "left", "right"]) compare(Drawer.edge(e, []), e)
        compare(Drawer.edge("left", ["bottom"]), "left")
    }
    function test_a_taskbar_there_sends_it_across() {
        compare(Drawer.edge("top", ["top"]), "bottom")
        compare(Drawer.edge("bottom", ["bottom"]), "top")
        compare(Drawer.edge("left", ["left"]), "right")
        compare(Drawer.edge("right", ["right", "bottom"]), "left")
    }
    function test_taskbars_on_both_leave_it_a_side() {
        compare(Drawer.edge("top", ["top", "bottom"]), "right")
        compare(Drawer.edge("left", ["left", "right", "top"]), "bottom")
        compare(Drawer.edge("top", ["top", "bottom", "left", "right"]), "")
    }
    function test_a_word_that_is_no_edge_is_the_usual_one() { compare(Drawer.edge("middle", []), "top"); compare(Drawer.edge(undefined, ["top"]), "bottom") }

    function test_the_room_it_takes() {
        const s = second, none = { left: 0, top: 0, right: 0, bottom: 0 }
        compare(Drawer.gaps(null, s), none)
        compare(Drawer.gaps({ x: 1920, y: 100, width: 1600, height: 8 }, null), none)
        compare(Drawer.gaps({ x: 1920, y: 100, width: 1600, height: 8 }, s), Object.assign({}, none, { top: 8 }))
        compare(Drawer.gaps({ x: 1920, y: 992, width: 1600, height: 8 }, s), Object.assign({}, none, { bottom: 8 }))
        compare(Drawer.gaps({ x: 1920, y: 100, width: 8, height: 848 }, s), Object.assign({}, none, { left: 8 }))
        compare(Drawer.gaps({ x: 3512, y: 152, width: 8, height: 848 }, s), Object.assign({}, none, { right: 8 }))
    }
}
