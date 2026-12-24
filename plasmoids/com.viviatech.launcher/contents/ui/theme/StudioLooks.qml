import QtQuick
import org.kde.kirigami as Kirigami
import Atom
import Rice

// The Theme page's Saved looks: each one drawn from what it holds (LookCard) and said in words, one press loads it (the one in focus previews on the desk map and the page); X or a right click: load, save over,
// delete. Then "This desk", as it is now, to save as a new look (a name card opens at it), and the desks from before the
// last few changes (ThemeModel steps: atom/undo.py keeps them, they go by themselves), to go back to in one press.
Column {
    id: lc
    required property Item studio
    readonly property var lk: studio.look
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    readonly property real cardW: Math.min(lc.d(400), lc.width)
    readonly property real cardH: cardW * 150 / 400
    readonly property var row: studio.row("looks")
    readonly property var looks: row ? row.items.filter(x => x.kind === "look") : []
    readonly property var steps: studio.model.steps.filter(s => s.desk && s.desk.look).reverse()
    function clock(at) {        // "14:32", and the day when that isn't today
        const t = new Date(at * 1000)
        return (t.toDateString() === new Date().toDateString() ? "" : Qt.formatDate(t, "ddd") + " ") + Qt.formatTime(t, "HH:mm")
    }
    readonly property var save: row ? row.items.find(x => x.kind === "save") : null

    StudioCap { studio: lc.studio; text: "Your looks"; note: lc.looks.length ? "" : "none yet: save this desk below" }
    Item { width: 1; height: lc.d(14) }
    Flow {
        width: lc.width
        spacing: lc.studio.cd(18)
        Repeater {
            model: lc.looks
            StudioCard {
                id: card
                required property var modelData
                studio: lc.studio
                picW: lc.cardW; picH: lc.cardH
                fkey: "look:" + modelData.name
                name: modelData.name
                words: pic.words
                current: !!modelData.current
                desc: "<b>" + modelData.name + "</b> " + pic.holds + (lc.studio.moreKey ? " " + lc.studio.moreKey + " for more." : "")
                act: "Load"
                property var look: modelData
                onActivated: lc.studio.model.apply(modelData)
                onMenu: lc.studio.lookMenu(modelData, card)
                LookCard { id: pic; studio: lc.studio; anchors.fill: parent; look: card.modelData.preset }
            }
        }
    }
    Item { width: 1; height: lc.d(40) }
    StudioCap { studio: lc.studio; text: "This desk"; note: "as it is now" }
    Item { width: 1; height: lc.d(14) }
    StudioCard {
        id: saveCard
        studio: lc.studio
        picW: lc.cardW; picH: lc.cardH
        fkey: "save"
        name: "Save this look"
        desc: "<b>Save this look</b> Keep everything on this page but Modules under a name."
        act: "Save as…"
        onActivated: lc.studio.saveLook(saveCard)
        LookCard {
            studio: lc.studio
            anchors.fill: parent
            dim: true
            look: lc.studio.model.deskLook
            Rectangle {
                anchors.centerIn: parent
                width: lc.d(64); height: width; radius: width / 2
                color: lc.lk.fg
                Text { anchors.centerIn: parent; text: "add"; color: lc.lk.surfaceLowest; font.family: Tokens.font.icons; font.pixelSize: lc.d(34) }
            }
        }
    }
    Item { visible: lc.steps.length > 0; width: 1; height: lc.d(40) }
    StudioCap { visible: lc.steps.length > 0; studio: lc.studio; text: "Before your last changes"; note: "the last few, they go by themselves" }
    Item { visible: lc.steps.length > 0; width: 1; height: lc.d(14) }
    Flow {
        width: lc.width
        spacing: lc.studio.cd(18)
        Repeater {
            model: lc.steps
            StudioCard {
                id: before
                required property var modelData
                studio: lc.studio
                picW: lc.cardW * 0.8; picH: lc.cardH * 0.8
                fkey: "step:" + modelData.id
                name: "Before " + modelData.what
                note: lc.clock(modelData.at)
                words: was.words
                desc: "<b>" + name + "</b> The desk as it was then, all of it: what you changed since goes with it, and Undo brings it back."
                act: "Go back"
                property var look: lc.studio.stepLook(modelData)
                onActivated: lc.studio.goBack(modelData)
                LookCard { id: was; studio: lc.studio; anchors.fill: parent; look: before.modelData.desk.look }
            }
        }
    }
}
