import QtQuick
import Rice

// What everything on the shell's sheet starts from (Sheet.qml makes it, sizes the glass by its implicit size and says what's under
// "given"). It has no look and no keys of its own: SheetPanel does the rest, and is what a panel usually starts from; this one is
// for a panel that sees to its keys, its scrolling and its rows itself (the calendar, the clipboard).
FocusScope {
    id: self
    // ---- given
    property RicePalette pal: null              // the screen's colours, for the glass it lies on
    property real ui: 1                         // how large things are on this screen: every length goes through u()
    property string screenName: ""
    property string kind: ""                    // what it was opened as (Shell.open)
    property var args: ({})                     // ... and with
    property var options: ({})                  // its own options as they're set, by their ids
    property real maxHeight: 100000             // the room there is: taller than this, it's cut off
    property bool fromTop: false                // it hangs from a taskbar at the top: what it adds goes under what's there, not over it

    // ---- what it says of itself
    property bool middle: false                 // in the middle of the screen, not at an island

    function u(n) { return Math.round(n * ui) }
    // each time it comes up: the keys are its own from here
    function enter() { forceActiveFocus() }
    function close() { Shell.close(kind) }
}
