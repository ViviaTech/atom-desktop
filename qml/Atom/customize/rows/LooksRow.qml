import QtQuick
import Atom
import Rice
import ".."
import "../../look"

// Whole looks, each drawn from itself: the ones you kept (`of` "mine"), or those that come with Atom ("ready").
CardsRow {
    id: row
    readonly property bool mine: row.spec.of === "mine"
    readonly property var studio: ({ d: n => row.ui.d(n * 0.6), look: row.ui.pal, model: row.c.model, colourOf: e => (row.c.screens.find(s => s.id === e.id) || {}).colours || {} })
    cards: row.mine ? row.c.looks.map(l => ({ id: l.name, name: l.name, line: l.current ? "What you have on now." : "Press it and all of it is on.", look: l, on: l.current === true, acts: [
                            { name: "Keep how it is now in it", icon: "sync", line: "Under this name, instead of what it holds.", run: "saveLook", with: l.name, sure: "Replace it?" },
                            { name: "Take it away", icon: "delete", line: "The look goes. What you have on stays.", run: "removeLook", with: l.name, sure: "For good?" }] }))
                    : row.c.ready.map(l => ({ id: l.id, name: l.name, line: l.desc, look: row.c.model.readyLook(l), ready: l, on: row.c.model.wearsReady(l) }))
    chosen: undefined
    across: 3
    shape: 0.66
    visible: row.cards.length > 0
    height: visible ? implicitHeight : 0
    onPicked: card => card.ready ? row.host.run("wearReady", card.ready) : row.host.run("wearLook", card.id)
    picture: LookCard { property var card: ({}); studio: row.studio; look: card.look || ({}); radius: row.ui.d(15) }
}
