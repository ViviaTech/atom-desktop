import QtQuick
import QtTest
import "../../qml/Atom/panels/parts/walk.js" as Walk

// The Control Center's key walk (qml/Atom/panels/parts/walk.js) on a sketch of its layout
// (tests/test_control_levels.py runs it with qmltestrunner):
//   left column (col 0): two tiles side by side, then a full-width level;   right column (col 1): two levels
TestCase {
    name: "Walk"

    function box(x, y, w, h) { return { x: x, y: y, width: w, height: h } }
    readonly property var tileA: box(0, 0, 180, 58)
    readonly property var tileB: box(190, 0, 180, 58)
    readonly property var tileC: box(0, 66, 180, 58)
    readonly property var screen: box(0, 140, 370, 44)
    readonly property var out: box(400, 20, 370, 44)
    readonly property var app: box(416, 70, 354, 40)
    function stops() {
        return [{ box: tileA, col: 0 }, { box: tileB, col: 0 }, { box: tileC, col: 0 }, { box: screen, col: 0 },
                { box: out, col: 1 }, { box: app, col: 1 }]
    }

    function test_down_and_up_stay_in_the_column() {
        const ss = stops()
        compare(Walk.nearest(tileA, 0, ss, 0, 1, 2), 2)            // the tile under it, not the wide level
        compare(Walk.nearest(tileB, 0, ss, 0, 1, 2), 3)            // nothing right under it: the level below
        compare(Walk.nearest(screen, 0, ss, 0, -1, 2), 2)          // up from the wide level: the nearer tile above
        compare(Walk.nearest(screen, 0, ss, 0, 1, 2), -1)          // the column's end: no jump to the other column
        compare(Walk.nearest(app, 1, ss, 0, -1, 2), 4)
    }

    function test_a_row_across_reaches_every_column() {
        // a header across both columns (-1): Up reaches it from either, Down from it goes to what's right under
        const head = box(300, -50, 34, 34), ss = stops().concat([{ box: head, col: -1 }])
        compare(Walk.nearest(tileB, 0, ss, 0, -1, 2), 6)
        compare(Walk.nearest(out, 1, ss, 0, -1, 2), 6)
        compare(Walk.nearest(head, -1, ss, 0, 1, 2), 1)
    }

    function test_left_and_right_cross_the_columns() {
        const ss = stops()
        compare(Walk.nearest(tileA, 0, ss, 1, 0, 2), 1)            // its neighbour first
        compare(Walk.nearest(tileB, 0, ss, 1, 0, 2), 4)            // then the other column, level with it
        compare(Walk.nearest(app, 1, ss, -1, 0, 2), 2)             // back: the one level with it (the second row)
        compare(Walk.nearest(out, 1, ss, -1, 0, 2), 1)             // the first row
        compare(Walk.nearest(tileA, 0, ss, -1, 0, 2), -1)          // the panel's edge
    }

    function test_sideways_goes_to_a_column_before_the_row_across() {
        const crumb = box(0, -40, 80, 30), low = box(0, 600, 60, 40), here = box(700, 20, 100, 60)
        compare(Walk.nearest(here, 1, [{ box: crumb, col: -1 }, { box: low, col: 0 }], -1, 0, 2), 1)
        compare(Walk.nearest(here, 1, [{ box: crumb, col: -1 }], -1, 0, 2), 0)         // (nothing else is that way)
    }

    function test_groups_in_reading_order() {
        // groups as found (any order): the left column's first, top to bottom, then the right one's
        const groups = [{ col: 1, y: 100 }, { col: 0, y: 140 }, { col: 1, y: 0 }, { col: 0, y: 0 }]
        compare(Walk.readingOrder(groups), [3, 1, 2, 0])
        compare(Walk.stepGroup(-1, 4, 1), 0)                       // nothing focused: Tab starts at the first
        compare(Walk.stepGroup(-1, 4, -1), 3)                      // Shift+Tab at the last
        compare(Walk.stepGroup(3, 4, 1), 0)                        // round
        compare(Walk.stepGroup(0, 4, -1), 3)
        compare(Walk.stepGroup(0, 0, 1), -1)
    }
}
