pragma ComponentBehavior: Bound
import QtQuick
import Rice
import "lights.js" as Lights

// A keyboard lit as it is, or as an effect would light it: `rows` of keys, in `first` and `second`, `bright` from 0 to 1.
Column {
    id: board
    required property Ui ui
    property var rows: Lights.LAPTOP
    property string effect: "static"
    property color first: ui.pal.primary
    property color second: ui.pal.tertiary
    property real bright: 1
    property bool on: true
    property bool live: true                    // the effect plays
    property real gap: ui.d(7)
    property real high: ui.d(38)
    property real corner: ui.d(9)
    spacing: board.gap
    property real t: 0
    // (thirty times a second is all a light needs)
    Timer { interval: 33; repeat: true; running: board.visible && board.live && board.on && Lights.moves(board.effect) && board.ui.pace > 0; onTriggered: board.t = (Date.now() % 4600) / 4600 }
    Repeater {
        model: board.rows.length
        Row {
            id: line
            required property int index
            readonly property int n: board.rows[line.index]
            readonly property bool space: line.index === board.rows.length - 1      // (its middle one is the space bar)
            spacing: board.gap
            readonly property real one: (board.width - (n - 1) * board.gap) / (n + (space ? 5 : 0))
            Repeater {
                model: line.n
                Rectangle {
                    id: key
                    required property int index
                    readonly property bool wide: line.space && index === Math.floor(line.n / 2) - 1
                    readonly property var is: Lights.key(board.effect, (key.x + key.width / 2) / Math.max(1, board.width), line.index / Math.max(1, board.rows.length - 1), line.index * 20 + key.index + 1, board.t)
                    readonly property color lit: key.is.hue === null ? C.mix(board.first, board.second, key.is.mix) : Qt.hsva(key.is.hue, 0.75, 1, 1)
                    width: line.one * (wide ? 6 : 1); height: board.high
                    radius: board.corner
                    color: board.on ? C.mix("#0c0e11", key.lit, 0.86 * board.bright * key.is.on) : "#14171b"
                }
            }
        }
    }
}
