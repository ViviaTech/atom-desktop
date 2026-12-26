import QtQuick
import Atom
import AtomBar
import Rice
import ".."

// The taskbar's style, each drawn along the bottom of the screen.
CardsRow {
    id: row
    cards: row.c.things("style").map(s => ({ id: s.key, name: s.name, line: s.line, preview: s.preview || {} }))
    across: 5
    shape: 0.74
    onPicked: card => row.set(card.id)
    picture: Bare {
        id: pic
        host: row.host
        Item {
            anchors { fill: parent; leftMargin: pic.unit * 12; rightMargin: pic.unit * 12 }
            StyleMini { preview: pic.card.preview || ({}); pal: ({ surfaceLowest: row.host.shownPal.surfaceLowest, fg: row.host.shownPal.fg, primary: row.host.shownPal.primary }); unit: pic.unit * 1.12 }
        }
    }
}
