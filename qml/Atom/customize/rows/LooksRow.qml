import QtQuick
import Atom
import Rice
import ".."

// Whole looks, each drawn from itself: the ones you kept (`of` "mine"), those that come with Atom ("ready"), or KDE's global themes ("kde"), by the
// picture KDE has of each. Pressing one wears it; one of KDE's opens what it would change first.
CardsRow {
    id: row
    readonly property string of: row.spec.of
    cards: row.of === "mine" ? row.c.looks.map(l => ({ id: l.name, name: l.name, line: l.current ? "What you have on now." : "Press it and all of it is on.", look: l, on: l.current === true, page: "mine:" + l.name }))
         : row.of === "kde" ? row.c.kdeLooks.map(t => ({ id: t.id, name: t.name, line: "See what it would change.", picture: t.picture, page: "kde:" + t.id }))
         : row.c.ready.map(l => ({ id: l.id, name: l.name, line: l.desc, look: row.c.model.readyLook(l, true), ready: l, on: row.c.model.wearsReady(l), page: "ready:" + l.id }))
    chosen: undefined
    across: 3
    shape: 0.55
    onPicked: card => row.of === "kde" ? row.host.go(["look", card.page]) : card.ready ? row.host.run("wearReady", card.ready) : row.host.run("wearLook", card.id)
    menuOf: card => [{ name: "What it wears", icon: "list_alt", act: () => row.host.go(["look", card.page]) }]
        .concat(row.of === "mine" ? [{ name: "Keep how it is now in it", icon: "sync", act: () => row.host.run("saveLook", card.id) }, null, { name: "Give it another name", icon: "edit", act: () => row.host.run("renameLook", card.id) }, { name: "Forget it", icon: "delete", act: () => row.host.run("forgetLook", card.id) }] : [])
    picture: Item {
        id: pic
        property var card: ({})
        Loader { anchors.fill: parent; active: !!pic.card.look; sourceComponent: LookCard { ui: row.ui; c: row.c; look: pic.card.look || ({}); radius: row.ui.d(15) } }
        RoundImage { visible: !pic.card.look; anchors.fill: parent; radius: row.ui.d(15); shadow: false; source: pic.card.picture ? "file://" + pic.card.picture : ""; sourceWidth: 360; fill: row.ui.g1 }
        Sym { visible: !pic.card.look && !pic.card.picture; anchors.centerIn: parent; ui: row.ui; size: 30; text: "auto_awesome"; opacity: 0.5 }
    }
}
