import QtQuick
import QtTest
import Atom

// What the shell keeps for all of its parts (qml/Atom/Shell.qml; tests/test_control_levels.py runs it with qmltestrunner).
TestCase {
    name: "Shell"

    // two taskbars with app icons on a screen: the strip at its top edge is the oldest one's, and the other's once that is gone
    function test_one_strip_on_a_screen() {
        compare(Shell.first("strip", "DP-1"), -1)
        Shell.stand("strip", "DP-1", 42, true)
        Shell.stand("strip", "DP-1", 7, true)
        Shell.stand("strip", "DP-2", 3, true)
        compare(Shell.first("strip", "DP-1"), 7)
        Shell.stand("strip", "DP-1", 7, true)              // (said twice)
        Shell.stand("strip", "DP-1", 7, false)
        compare(Shell.first("strip", "DP-1"), 42)
        compare(Shell.first("strip", "DP-2"), 3)
        Shell.stand("strip", "DP-1", 42, false)
        compare(Shell.first("strip", "DP-1"), -1)
    }
}
