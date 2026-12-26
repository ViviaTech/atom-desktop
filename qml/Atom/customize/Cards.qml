pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice

// Choices as pictures, `across` of them in a line, each with its name under it: `cards` [{ id, name, line, ... }], `picture` draws one (it
// gets `card`, and `u`, its width in 190ths). The one in use has a ring. `view`: what scrolls; far from what's seen, nothing is drawn.
Grid {
    id: grid
    required property Ui ui
    property var cards: []
    property var chosen: undefined              // the id in use
    property int across: [3, 3, 2, 3, 4, 5, 3, 4, 4, 5, 5][Math.min(10, grid.cards.length)]
    property real shape: 0.62                   // a picture's height to its width
    property bool names: true
    // (a long one in two lines, and room for them under all)
    readonly property int lines: grid.names && grid.cards.some(c => (c.name || "").length * ui.d(15) * 0.55 > grid.one) ? 2 : 1
    property Component picture
    property Flickable view: null
    property string what: ""                    // what they're choices of, for a screen reader
    signal picked(var card)
    property var more_: card => false           // has it something else that can be done with it?
    signal more(var card, Item from)            // ... it was asked for: the right button, the Menu key, the dots in its corner

    columns: grid.across
    columnSpacing: ui.d(12)
    rowSpacing: ui.d(grid.names ? 14 : 12)
    readonly property real one: Math.floor((grid.width - (grid.across - 1) * grid.columnSpacing) / grid.across)
    // (what's in sight, in the grid's own measure)
    readonly property real from: { const v = grid.view; if (!v) return -1e9; v.contentY; v.contentHeight; return v.contentItem.mapToItem(grid, 0, v.contentY).y }
    Repeater {
        model: grid.cards.length
        Press {
            id: card
            required property int index
            readonly property var c: grid.cards[card.index] || ({})
            readonly property bool near: !grid.view || card.y + card.height > grid.from - grid.view.height * 0.6 && card.y < grid.from + grid.view.height * 1.6
            ui: grid.ui
            on: grid.chosen !== undefined && card.c.id === grid.chosen || card.c.on === true
            label: (grid.what ? grid.what + ": " : "") + (card.c.name || "")
            line: card.c.line || ""
            Accessible.role: Accessible.RadioButton
            Accessible.checked: on
            width: grid.one
            height: pic.height + (grid.names ? grid.ui.d(28 + 19 * (grid.lines - 1)) : 0)
            radius: grid.ui.d(15)
            readonly property Item ringItem: pic
            onPressed: grid.picked(card.c)
            readonly property bool rich: grid.more_(card.c)
            onAsked: if (card.rich) grid.more(card.c, pic)
            menus: !card.rich
            Item {
                id: pic
                property real radius: card.radius
                width: parent.width; height: Math.round(width * grid.shape)
                scale: card.held ? 0.97 : 1
                Behavior on scale { NumberAnimation { duration: Tokens.fast } }
                Loader {
                    anchors.fill: parent
                    active: card.near
                    sourceComponent: grid.picture
                    onLoaded: { item.card = Qt.binding(() => card.c); if (item.lit !== undefined) item.lit = Qt.binding(() => card.lit) }
                }
                PushChip {
                    id: dots
                    anchors { right: parent.right; top: parent.top; margins: grid.ui.d(7) }
                    ui: grid.ui; high: 28; symbol: 18; icon: "more_horiz"
                    visible: card.rich
                    focusStop: false                // (the Menu key does it)
                    opacity: card.lit || dots.lit ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
                    label: "More of " + (card.c.name || ""); line: "What else can be done with it."
                    onPressed: grid.more(card.c, dots)
                    Rectangle { z: -2; anchors.fill: parent; radius: height / 2; color: C.alpha(grid.ui.pal.surfaceLowest, 0.8) }
                }
                Rectangle {
                    anchors { fill: parent; margins: card.on ? -grid.ui.d(2.5) : 0 }
                    radius: card.radius + (card.on ? grid.ui.d(2.5) : 0)
                    color: "transparent"
                    border { width: card.on ? grid.ui.d(2.5) : 1; color: card.on ? grid.ui.lens : card.lit ? C.alpha(grid.ui.ink, 0.5) : grid.ui.rim }
                }
            }
            Label {
                visible: grid.names
                anchors { left: parent.left; right: parent.right; top: pic.bottom; topMargin: grid.ui.d(7) }
                ui: grid.ui
                size: 15
                wrapMode: Text.Wrap
                maximumLineCount: grid.lines
                lineHeight: 0.95
                weight: Font.DemiBold
                dim: !card.on && !card.lit
                horizontalAlignment: Text.AlignHCenter
                text: card.c.name || ""
            }
        }
    }
}
