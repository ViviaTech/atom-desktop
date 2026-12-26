import QtQuick
import Atom

// What sits on a widget of the desktop, or has something to say there (docs/ADDONS.md, "On the desktop"): a character, a plant, a
// message. It covers its widget's whole window: `spot` is the edge it stands on, in here. It may draw 104 design pixels over that
// and 370 to either side of its middle.
//
//   DeskFigure {
//       touch: [leaf]
//       Rectangle { id: leaf; width: 12 * u; height: 30 * u; x: spot.x + spot.width / 2 - width / 2; y: spot.y - height; color: widget.accent }
//   }
Item {
    // ---- given
    property DeskWidget widget: null            // what it's on: its accent, ink, dark, toRight, textSize; say(id, { text, color, priority, wrap, onClick }), hush(id)
    property var desk: null                     // the desktop (DeskWidget.qml)
    property var options: ({})                  // its own options, by their ids
    property rect spot: Qt.rect(0, 0, 0, 0)     // the edge it stands on: x, y and the width that's there; no width: it stands nowhere
    property bool hovered: false                // the pointer is on the widget or on it
    property bool still: false
    property bool awake: true                   // it can be seen
    readonly property real u: widget ? widget.u : 1

    // ---- what it says of itself
    property list<Item> touch                   // what takes the pointer
}
