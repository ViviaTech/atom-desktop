pragma ComponentBehavior: Bound
import QtQuick
import Atom
import ".."

// What the rows of pictures are: their heading over the cards (Cards.qml), and under them what can be done with the one that was asked
// about, where it has any (`acts`: [{ name, icon, line, run, with, sure: what a second press must say yes to }]). Each kind of them says
// which cards, and draws them.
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
    RowHead { id: head; row: row; now: row.now }
    Cards {
        id: grid
        y: head.height
        width: row.width
        ui: row.ui
        what: row.name
        chosen: row.chosen
        view: row.host.sheetView
        onPicked: card => { row.about = ""; row.picked(card) }
        onMore: card => { row.asked = ""; row.about = card.acts && row.about !== card.id ? card.id : "" }
    }
    property string about: ""                   // the card asked about, by its id
    property string asked: ""                   // the act that waits for its second press
    readonly property var card: row.about ? row.cards.find(x => x.id === row.about) || null : null
    Rectangle {
        y: grid.y + grid.height + row.ui.d(12)
        visible: !!row.card
        width: row.width
        height: visible ? acts.y + acts.height + row.ui.d(12) : 0
        radius: row.ui.d(18)
        color: row.ui.g1
        Label { id: name; x: row.ui.d(16); y: row.ui.d(12); ui: row.ui; weight: Font.DemiBold; width: parent.width - 2 * x - row.ui.d(40); text: row.card ? row.card.name : "" }
        PushChip { anchors { right: parent.right; top: parent.top; margins: row.ui.d(6) } ui: row.ui; high: 32; symbol: 18; quiet: true; icon: "close"; label: "Close"; line: "Leave it as it is."; onPressed: row.about = "" }
        Flow {
            id: acts
            x: row.ui.d(12); y: name.y + name.height + row.ui.d(10)
            width: parent.width - 2 * x
            spacing: row.ui.d(6)
            Repeater {
                model: (row.card && row.card.acts) || []
                PushChip {
                    required property var modelData
                    ui: row.ui; high: 36; symbol: 19
                    icon: modelData.icon; line: modelData.line || ""
                    on: row.asked === modelData.name
                    text: on ? modelData.sure : modelData.name
                    onPressed: { if (modelData.sure && !on) { row.asked = modelData.name; return } const a = modelData; row.about = ""; row.asked = ""; row.host.run(a.run, a.with) }
                }
            }
        }
    }
}
