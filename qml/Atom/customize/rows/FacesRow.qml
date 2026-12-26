import QtQuick
import Atom
import Rice
import ".."

// A clock's faces, each drawn by itself on this screen's wallpaper as it would stand there: the desktop's clock (`desk`), or the lock screen's.
CardsRow {
    id: row
    readonly property bool lock: row.spec.lock === true
    readonly property var given: row.c.given(row.lock)
    property date now: new Date()
    Timer { interval: 20000; repeat: true; running: true; onTriggered: row.now = new Date() }
    cards: row.c.things("face").filter(f => (f.where || []).indexOf(row.lock ? "lock" : "desktop") >= 0).map(f => ({ id: f.key, name: f.name, line: f.line, face: f }))
        .concat(row.lock ? [{ id: "plasma", name: "Plasma's own", line: "KDE's lock screen, with your wallpaper." }] : [])
    across: row.cards.length > 4 ? 3 : 4
    onPicked: card => row.set(card.id)
    picture: Bare {
        id: pic
        host: row.host
        Loader {                                // (at its screen's size, made small)
            readonly property var g: row.given
            active: !!pic.card.face && !!g && !!g.places && !!g.places[pic.card.id]
            source: active ? Things.url(pic.card.face) : ""
            width: g ? g.w : 0; height: g ? g.h : 0
            anchors.centerIn: parent
            scale: g && g.h ? Math.max(pic.width / g.w, pic.height / g.h) : 1
            onLoaded: {
                item.still = true
                item.small = true
                if (item.desk !== undefined) item.desk = !row.lock
                if (!row.lock && item.dateStyle !== undefined) item.dateStyle = Qt.binding(() => row.c.get("desk.clock.date"))
                item.d = Qt.binding(() => Object.assign({}, row.given, { place: row.given.places[pic.card.id], near: (row.given.masks || {})[pic.card.id] || "", size: 1, options: Prefs.optionsOf(pic.card.face) }))
                item.now = Qt.binding(() => row.now)
            }
        }
        Column {
            visible: !pic.card.face
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height * 0.2
            Label { anchors.horizontalCenter: parent.horizontalCenter; ui: row.ui; size: 20; text: Region.time(row.now); color: "#ffffff" }
            Label { anchors.horizontalCenter: parent.horizontalCenter; ui: row.ui; size: 9.5; text: Region.date(row.now, "ddd d MMM"); color: "#ffffff" }
        }
    }
}
