import QtQuick
import Atom
import Rice
import ".."

// A clock's faces, each drawn by itself on this screen's wallpaper as it would stand there: the desktop's clock (`desk`), or the lock screen's.
CardsRow {
    id: row
    readonly property bool lock: row.spec.lock === true
    readonly property string widgetId: { const m = /^desk\.([^.]+)\./.exec(row.path); return m ? m[1] : "clock" }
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
        readonly property size drawn: Qt.size(Math.ceil(pic.width * 4), Math.ceil(pic.height * 4))      // (made small from there: thin words fall apart otherwise)
        FaceView { anchors.fill: parent; c: row.c; face: pic.card.face; lock: row.lock; now: row.now }
        Loader {                                // (one the desktop's clock draws by itself: that clock)
            readonly property var g: row.given
            readonly property var place: pic.card.face && !pic.card.face.file && g && g.places ? g.places[pic.card.id] || null : null
            readonly property var clock: row.c.things("widget").find(w => w.clock) || null
            active: !!place && !!clock
            width: g ? g.w : 0; height: g ? g.h : 0
            anchors.centerIn: parent
            scale: g && g.h ? Math.max(pic.width / g.w, pic.height / g.h) : 1
            layer { enabled: active; smooth: true; mipmap: true; textureSize: pic.drawn }
            sourceComponent: WidgetView {
                id: view
                readonly property var g: parent.g
                still: true
                desk: ({ pal: row.host.shownPal, now: row.now, weather: null, player: null, theme: "", screen: { name: row.c.shown.name, w: view.g.w, h: view.g.h, scale: view.g.scale } })
                entry: ({ id: row.widgetId, url: Things.url(parent.clock), options: { face: pic.card.id, date: row.c.get("desk." + row.widgetId + ".date") }, box: parent.place.box, align: parent.place.align, ink: parent.place.ink,
                          back: "none", u: 1, plate: 0, figures: [], mask: (view.g.masks || {})[pic.card.id] || "", face: { url: "", d: { place: parent.place } } })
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
