pragma ComponentBehavior: Bound
import QtQuick
import Atom
import ".."

// What the rows of pictures are: their heading over the cards (Cards.qml), and for each what else can be done with it (`menuOf`: the menu's
// items, Menu.qml; none: it has no menu of its own). Each kind of them says which cards, and draws them.
SettingRow {
    id: row
    property alias cards: grid.cards
    property alias picture: grid.picture
    property alias across: grid.across
    property alias shape: grid.shape
    property alias names: grid.names
    property var chosen: row.value
    property string now: (grid.cards.find(x => x.id === row.chosen) || {}).name || ""
    signal picked(var card)
    property var menuOf: null
    Cards {
        id: grid
        y: head.height
        width: row.width
        ui: row.ui
        what: row.name
        chosen: row.chosen
        view: row.host.sheetView
        more_: card => !!row.menuOf && row.menuOf(card).length > 0
        onPicked: card => row.picked(card)
        onMore: (card, from) => row.host.menu({ from: from, name: card.name, items: row.menuOf(card) })
    }
    RowHead { id: head; row: row; now: row.now }
}
