import QtQuick
import Atom
import Rice
import ".."
import "../../look"

// What a surface is made of (`area`; "": all of them at once), each material as it looks on this screen, and the mixes: a material with what
// was added to it, kept under a name.
CardsRow {
    id: row
    readonly property string area: row.spec.area || ""
    readonly property string from: row.area || "taskbar"
    readonly property var worn: row.area ? row.value : row.c.surfaces.map(p => row.c.get(p + ".material")).reduce((a, b) => a === b ? a : undefined)
    readonly property var mix: row.area && !row.spec.none ? Prefs.mixes.find(m => { const on = Prefs.mixOn(m, row.area); return Object.keys(on).every(p => row.c.get(p) === on[p]) }) || null : null
    readonly property var list: row.spec.none ? Prefs.materialList.filter(m => Prefs.keyMaterials.indexOf(m.key) >= 0) : Prefs.materialList
    cards: (row.spec.none ? [{ id: "", name: "None", line: "A light fill, no material." }] : [])
        .concat(row.list.map(m => ({ id: m.key, name: m.name, line: m.line })))
        .concat(row.spec.none ? [] : Prefs.mixes.map(m => ({ id: "mix:" + m.id, name: m.name, line: "One of your mixes.", mix: m, material: m.material,
                                                                    acts: [{ name: "Take it away", icon: "delete", line: "What wears it keeps how it looks.", run: "removeMix", with: m.id, sure: "For good?" }] })))
    across: 4
    chosen: row.mix ? "mix:" + row.mix.id : row.worn
    onPicked: card => {
        if (card.mix) { for (const a of row.area ? [row.area] : row.c.surfaces) { const on = Prefs.mixOn(card.mix, a); for (const p in on) row.c.set(p, on[p]) } }
        else if (row.area) row.set(card.id)
        else row.host.run("everywhere", card.id)
    }
    picture: Swatch {
        id: sw
        property var card: ({})
        scene: row.host.swatches
        radius: row.ui.d(15)
        area: row.from
        material: card.material || card.id || "solid"
        pal: card.mix ? mixed : row.host.shownPal
        RicePalette {               // (its own choices, not the screen's)
            id: mixed
            given: true
            values: sw.card.mix ? Object.assign({}, row.host.shownPal.values, { _set: Prefs.mixOn(sw.card.mix, row.from) }) : row.host.shownPal.values
        }
    }
}
