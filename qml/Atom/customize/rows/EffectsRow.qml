pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../lights.js" as Lights

// What a keyboard's lights do: the screen's colours, or one of the effects it has by hand, each on a few keys that do it.
CardsRow {
    id: row
    readonly property string at: "lights." + row.spec.keyboard + "."
    readonly property bool hand: row.c.get(row.at + "mode") === "manual"
    readonly property var names: ({ "static": "One colour", breathe: "Breathing", reactive: "As you type", two: "Two colours", gradient: "Two colours" })
    cards: [{ id: "auto", name: "The screen's", line: "The colours of the screen it follows.", effect: "gradient" }].concat(row.c.answers(row.option).map(a => ({ id: a[0], name: row.names[a[0]] || a[1], line: row.line, effect: a[0] })))
    across: row.cards.length > 6 ? 4 : 3
    shape: 0.5
    chosen: row.hand ? row.value : "auto"
    usual: !row.hand
    usually: "The screen's"
    back: () => row.c.set(row.at + "mode", "auto")
    onPicked: card => {
        if (card.id === "auto") return row.c.set(row.at + "mode", "auto")
        row.c.set(row.at + "mode", "manual")
        row.set(card.id)
    }
    picture: Rectangle {
        id: pic
        property var card: ({})
        property bool lit: false
        readonly property bool on: row.chosen === pic.card.id
        radius: row.ui.d(15)
        color: "#0b0d10"
        LitKeys {
            anchors.centerIn: parent
            width: parent.width * 0.78
            ui: row.ui
            rows: [6, 6, 6]
            gap: row.ui.d(4); high: row.ui.d(15); corner: row.ui.d(4)
            effect: pic.card.effect || "static"
            first: pic.card.id === "auto" ? row.host.shownPal.primary : row.c.get(row.at + "colour") || row.host.shownPal.primary
            second: pic.card.id === "auto" ? row.host.shownPal.tertiary : pic.card.effect === "gradient" || pic.card.effect === "two" ? row.c.get(row.at + "colour2") || row.host.shownPal.tertiary : first
            live: pic.lit || pic.on
            t: 0.3
        }
    }
}
