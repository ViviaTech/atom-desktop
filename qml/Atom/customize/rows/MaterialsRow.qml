import QtQuick
import Atom
import Rice
import ".."

// What a surface is made of (`area`; "": all of them at once), each material as it looks on this screen, and the mixes: a material with what
// was added to it, kept under a name.
CardsRow {
    id: row
    readonly property string area: row.spec.area || ""
    readonly property string from: row.area || "taskbar"
    readonly property var worn: row.area ? row.value : row.c.surfaces.map(p => row.c.get(p + ".material")).reduce((a, b) => a === b ? a : undefined)
    readonly property var mix: row.spec.none ? null : Prefs.mixes.find(m => (row.area ? [row.area] : row.c.surfaces).every(a => {
        const on = Prefs.mixOn(m, a); return Object.keys(on).every(p => row.c.get(p) === on[p])
    })) || null
    readonly property var list: row.spec.none ? Prefs.materialList.filter(m => Prefs.keyMaterials.indexOf(m.key) >= 0) : Prefs.materialList
    cards: (row.spec.none ? [{ id: "", name: "None", line: "A light fill, no material." }] : [])
        .concat(row.list.map(m => ({ id: m.key, name: m.name, line: m.line })))
        .concat(row.spec.none ? [] : Prefs.mixes.map(m => ({ id: "mix:" + m.id, name: m.name, line: "One of your mixes.", mix: m, material: m.material })))
    across: 4
    menuOf: card => card.mix ? [{ name: "Take it away", icon: "delete", line: "What wears it keeps how it looks.", act: () => row.host.run("removeMix", card.mix.id) }] : []
    chosen: row.mix ? "mix:" + row.mix.id : row.worn
    onPicked: card => {
        if (card.mix) { for (const a of row.area ? [row.area] : row.c.surfaces) { const on = Prefs.mixOn(card.mix, a); for (const p in on) row.c.set(p, on[p]) } }
        else if (row.area) row.set(card.id)
        else row.host.run("everywhere", card.id)
    }
    picture: Item {
        id: box
        property var card: ({})
        readonly property bool plain: !box.card.mix && box.card.id === ""
        Loader {
            anchors.fill: parent
            active: !box.plain
            sourceComponent: Swatch {
                scene: row.host.swatches
                radius: row.ui.d(15)
                area: row.from
                material: box.card.material || box.card.id || "solid"
                pal: box.card.mix ? mixed : row.host.shownPal
                RicePalette {               // (its own choices, not the screen's)
                    id: mixed
                    given: true
                    values: box.card.mix ? Object.assign({}, row.host.shownPal.values, { _set: Prefs.mixOn(box.card.mix, row.from) }) : row.host.shownPal.values
                }
            }
        }
        Rectangle {                         // ("None" on keyboard keys: a light translucent fill, distinct from Solid)
            visible: box.plain
            anchors.fill: parent
            radius: row.ui.d(15)
            color: C.alpha(row.host.shownPal.surfaceLowest, 0.55)
            border { width: 1; color: C.alpha(row.host.shownPal.fg, 0.14) }
            clip: true
            Rectangle {
                anchors { right: parent.right; bottom: parent.bottom; rightMargin: -row.ui.d(6); bottomMargin: -row.ui.d(6) }
                width: parent.width * 0.72; height: parent.height * 0.64
                radius: row.ui.d(11)
                color: C.alpha(C.mix(row.host.shownPal.light ? row.host.shownPal.surfaceLowest : row.host.shownPal.surfaceHigh, row.host.shownPal.fg, 0.1), Prefs.ownKeys.amount)
                border { width: 1; color: C.alpha(row.host.shownPal.fg, 0.24) }
                Label { x: row.ui.d(14); y: row.ui.d(10); ui: row.ui; size: 16; weight: Font.DemiBold; text: "A"; color: row.host.shownPal.fg }
            }
        }
    }
}
