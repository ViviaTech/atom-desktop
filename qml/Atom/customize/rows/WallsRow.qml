pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// Your pictures, by the accent each would give (the dot), and by mood. Press one and the screen, and everything that takes its colours from it,
// wears it. At first the ones that are on and a few more: what there is to set of a wallpaper comes under them, and isn't to be under all of them.
SettingRow {
    id: row
    property string mood: ""
    readonly property var all: row.c.walls
    readonly property var shown: row.mood ? row.all.filter(w => w.mood === row.mood) : row.all
    readonly property var moods: [["", "All", row.all.length]].concat(["neon", "soft", "void", "light", "graphite"].map(m => [m, m[0].toUpperCase() + m.slice(1), row.all.filter(w => w.mood === m).length]).filter(m => m[2]))
    readonly property int few: 9
    property bool whole: false                  // all of them asked for
    readonly property bool cut: !row.whole && !row.mood && row.all.length > row.few + 3
    readonly property var first: {
        const on = row.c.screens.map(s => s.image), worn = w => on.indexOf(w.id) >= 0
        return row.all.filter(worn).concat(row.all.filter(w => !worn(w))).slice(0, row.few)
    }
    Flow {
        id: chips
        width: row.width
        spacing: row.ui.d(6)
        Repeater {
            model: row.moods
            PushChip { required property var modelData; ui: row.ui; high: 34; text: modelData[1] + "  " + modelData[2]; on: row.mood === modelData[0]; line: modelData[0] ? "Those Atom reads as " + modelData[1].toLowerCase() + "." : "All of them, by the accent they give."; onPressed: row.mood = modelData[0] }
        }
    }
    readonly property var starred: row.c.get("wallpaper.starred") || []
    Cards {
        id: grid
        y: chips.height + row.ui.d(16)
        width: row.width
        ui: row.ui
        across: 3
        shape: 0.56
        view: row.host.sheetView
        what: "Wallpaper"
        cards: row.cut ? row.first : row.shown
        chosen: row.c.shown.image
        more_: () => true
        onPicked: card => row.host.run("wall", card.id)
        onMore: (card, from) => row.host.menu({ from: from, name: card.name, items: [
            { name: "Put it on", icon: "wallpaper", act: () => row.host.run("wall", card.id) },
            row.c.many ? { name: "On every screen", icon: "select_all", act: () => row.host.run("wallAll", card.id) } : undefined,
            { name: row.starred.indexOf(card.id) >= 0 ? "Not starred any more" : "Star it", icon: "star", line: "The starred ones can take turns by themselves.", act: () => row.host.run("star", card.id) }].filter(i => i !== undefined) })
        picture: Item {
            id: pic
            property var card: ({})
            property bool lit: false
            readonly property bool star: row.starred.indexOf(pic.card.id) >= 0
            RoundImage { anchors.fill: parent; radius: row.ui.d(15); shadow: false; source: row.c.model.pic(pic.card.thumb); sourceWidth: 400; fill: row.ui.g1; fadeIn: true }
            Column {                            // (whose it is now)
                x: row.ui.d(7); y: row.ui.d(7)
                spacing: row.ui.d(4)
                Repeater {
                    model: row.c.many ? row.c.screens.filter(s => s.image === pic.card.id).map(s => s.label) : []
                    Rectangle {
                        required property string modelData
                        width: Math.min(pic.width - row.ui.d(44), Math.ceil(on.implicitWidth) + 2 * row.ui.d(7)); height: row.ui.d(26); radius: row.ui.d(9)
                        color: Qt.rgba(0, 0, 0, 0.66)
                        Label { id: on; anchors { fill: parent; leftMargin: row.ui.d(7); rightMargin: row.ui.d(7) } ui: row.ui; size: 13; weight: Font.DemiBold; text: parent.modelData; elide: Text.ElideMiddle; color: "#ffffff" }
                    }
                }
            }
            Rectangle {                         // (a video)
                visible: pic.card.moves === true
                anchors { right: parent.right; top: parent.top; margins: row.ui.d(6) }
                width: row.ui.d(27); height: width; radius: width / 2
                color: Qt.rgba(0, 0, 0, 0.6)
                Sym { anchors.centerIn: parent; ui: row.ui; size: 17; text: "movie"; color: "#ffffff" }
            }
            Rectangle { visible: !!pic.card.accent; anchors { right: parent.right; bottom: parent.bottom; margins: row.ui.d(9) } width: row.ui.d(13); height: width; radius: width / 2; color: pic.card.accent || "transparent"; border { width: row.ui.d(1.5); color: Qt.rgba(0, 0, 0, 0.45) } }
            PushChip {
                id: star
                anchors { left: parent.left; bottom: parent.bottom; margins: row.ui.d(6) }
                ui: row.ui; high: 30
                focusStop: false                // (its menu has it)
                opacity: pic.star || pic.lit || star.lit ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
                label: "Star " + (pic.card.name || ""); line: "The starred ones can take turns by themselves."
                onPressed: row.host.run("star", pic.card.id)
                Rectangle { anchors.fill: parent; radius: width / 2; color: Qt.rgba(0, 0, 0, 0.6) }
                Sym { anchors.centerIn: parent; ui: row.ui; size: 19; text: "star"; color: pic.star ? "#ffd76a" : "#ffffff"; font.variableAxes: ({ FILL: pic.star ? 1 : 0, wght: 400 }) }
            }
        }
    }
    PushChip {
        visible: row.cut
        y: grid.y + grid.height + row.ui.d(14)
        ui: row.ui
        icon: "expand_more"
        text: "Show all " + row.all.length
        onPressed: row.whole = true
    }
}
