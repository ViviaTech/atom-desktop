pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../../look"
import "../../panels/parts"

// Pictures from wallhaven: describe one, or start from an idea; press what you like and it's yours, and on the screen.
SettingRow {
    id: row
    readonly property Online on: row.c.online
    Field {
        id: field
        width: row.width
        pal: row.ui.pal
        ui: row.ui.k * 1.25
        keeps: true
        placeholder: "Cozy rain, night city, mountains…"
        Component.onCompleted: text = row.on.asked
        onEntered: { row.on.look(text, false); field.leave() }
        onCancelled: text = row.on.asked
        Connections { target: row.on; function onAskedChanged() { if (!field.typing) field.text = row.on.asked } }
    }
    Flow {
        id: ideas
        y: field.height + row.ui.d(12)
        width: row.width
        spacing: row.ui.d(6)
        Repeater {
            model: row.on.recent.map(q => ({ q: q, before: true })).concat(row.on.ideas.map(q => ({ q: q, before: false })), [{ q: "", before: false }])
            PushChip { required property var modelData; ui: row.ui; high: 34; symbol: 17; icon: !modelData.q ? "casino" : modelData.before ? "history" : ""; text: modelData.q || "Surprise me"; on: !!modelData.q && row.on.asked === modelData.q; line: !modelData.q ? "Anything that goes with your taste." : modelData.before ? "You looked for this before: the next ones you don't have." : "An idea to start from."; onPressed: row.on.look(modelData.q, false) }
        }
    }
    Label {
        id: says
        y: ideas.y + ideas.height + row.ui.d(18)
        visible: text !== ""
        ui: row.ui; dim: true; width: row.width; wrapMode: Text.Wrap
        text: row.on.state_ === "error" ? "wallhaven didn't answer. Look at the connection, then try again."
            : row.on.state_ === "empty" ? (row.on.found.length ? "That's all of them." : "Nothing new for that. Try other words.")
            : row.on.state_ === "busy" && !row.on.found.length ? "Looking on wallhaven…" : row.on.found.length ? "" : "From wallhaven.cc: scenery shaped for this screen, none you have already."
    }
    Cards {
        id: grid
        y: says.y + (says.visible ? says.height + row.ui.d(12) : 0)
        width: row.width
        ui: row.ui
        across: 3
        names: false
        view: row.host.sheetView
        what: "From wallhaven"
        cards: row.on.found.map(r => ({ id: r.id, name: r.res, url: r.url, thumb: r.thumb, is: row.on.fetched[r.id] || "", on: !!row.on.fetched[r.id] && row.on.fetched[r.id] === row.c.shown.image,
                                        line: r.res + (r.fav ? ", liked " + r.fav + " times" : "") + (row.on.fetched[r.id] ? ". It's yours now: press it to put it on." : ". Press it and it's yours, and on.") }))
        onPicked: card => row.on.fetch(card)
        picture: Item {
            id: pic
            property var card: ({})
            RoundImage { anchors.fill: parent; radius: row.ui.d(15); shadow: false; source: pic.card.thumb ? "file://" + pic.card.thumb : ""; sourceWidth: 340; fill: row.ui.g1; fadeIn: true; opacity: pic.card.is === "busy" ? 0.45 : 1; Behavior on opacity { NumberAnimation { duration: Tokens.base } } }
            Rectangle {
                visible: !!pic.card.is
                x: row.ui.d(9); y: parent.height - height - row.ui.d(9)
                width: row.ui.d(28); height: width; radius: width / 2
                color: C.alpha(row.ui.pal.surfaceLowest, 0.8)
                Sym { id: sign; anchors.centerIn: parent; ui: row.ui; size: 18; text: pic.card.is === "busy" ? "progress_activity" : "check"; RotationAnimator on rotation { running: pic.card.is === "busy" && Tokens.ms(100) > 0; from: 0; to: 360; duration: 1100; loops: Animation.Infinite; onRunningChanged: if (!running) sign.rotation = 0 } }
            }
        }
    }
    PushChip {
        y: grid.y + grid.height + row.ui.d(16)
        visible: row.on.found.length > 0 && row.on.state_ !== "empty"
        height: visible ? implicitHeight : 0
        ui: row.ui; icon: "expand_more"; text: row.on.state_ === "busy" ? "Looking…" : "More of these"; line: "The next ones for “" + row.on.asked + "”."
        enabled: row.on.state_ !== "busy"
        onPressed: row.on.look(row.on.asked, true)
    }
}
