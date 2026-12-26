pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../../look"

// Your pictures, by the accent each would give (the dot), and by mood. Press one and the screen, and everything that takes its colours from it,
// wears it.
SettingRow {
    id: row
    property string mood: ""
    readonly property var all: row.c.walls
    readonly property var shown: row.mood ? row.all.filter(w => w.mood === row.mood) : row.all
    readonly property var moods: [["", "All", row.all.length]].concat(["neon", "soft", "void", "light", "graphite"].map(m => [m, m[0].toUpperCase() + m.slice(1), row.all.filter(w => w.mood === m).length]).filter(m => m[2]))
    Flow {
        id: chips
        width: row.width
        spacing: row.ui.d(6)
        Repeater {
            model: row.moods
            PushChip { required property var modelData; ui: row.ui; high: 34; text: modelData[1] + "  " + modelData[2]; on: row.mood === modelData[0]; line: modelData[0] ? "Those Atom reads as " + modelData[1].toLowerCase() + "." : "All of them, by the accent they give."; onPressed: row.mood = modelData[0] }
        }
    }
    Cards {
        y: chips.height + row.ui.d(14)
        width: row.width
        ui: row.ui
        across: 4
        names: false
        view: row.host.sheetView
        what: "Wallpaper"
        cards: row.shown
        chosen: row.c.shown.image
        onPicked: card => row.host.run("wall", card.id)
        picture: Item {
            id: pic
            property var card: ({})
            property bool lit: false
            RoundImage { anchors.fill: parent; radius: row.ui.d(15); shadow: false; source: row.c.model.pic(pic.card.thumb); sourceWidth: 260; fill: row.ui.g1; fadeIn: true }
            Row {                               // (whose it is now)
                x: row.ui.d(7); y: row.ui.d(7)
                spacing: row.ui.d(4)
                Repeater {
                    model: row.c.many ? row.c.screens.filter(s => s.image === pic.card.id).map(s => s.label) : []
                    Rectangle {
                        required property string modelData
                        width: on.implicitWidth + row.ui.d(14); height: row.ui.d(21); radius: height / 2
                        color: C.alpha(row.ui.pal.surfaceLowest, 0.78)
                        Label { id: on; anchors.centerIn: parent; ui: row.ui; size: 12; weight: Font.DemiBold; text: parent.modelData }
                    }
                }
            }
            Rectangle { visible: !!pic.card.accent; x: row.ui.d(9); y: parent.height - height - row.ui.d(9); width: row.ui.d(pic.lit ? 15 : 11); height: width; radius: width / 2; color: pic.card.accent || "transparent"; border { width: 1.5; color: Qt.rgba(0, 0, 0, 0.45) } Behavior on width { NumberAnimation { duration: Tokens.fast } } }
        }
    }
}
