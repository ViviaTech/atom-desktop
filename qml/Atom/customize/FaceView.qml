import QtQuick
import Atom
import Rice

// A lock screen's face (or a clock of the desktop's that is one), as it stands on the screen looked at, made to fill this. `lock`: as the lock
// screen shows it, else as the desktop does.
Item {
    id: view
    required property Here c
    required property var face                  // the Thing
    property bool lock: false
    property bool small: true                   // (a card: the least of its words)
    property date now: new Date()
    readonly property var g: view.c.given(view.lock)
    readonly property bool there: !!view.face && !!view.face.file && !!view.g && !!view.g.places && !!view.g.places[view.face.key]
    readonly property size drawn: Qt.size(Math.ceil(view.width * 4), Math.ceil(view.height * 4))      // (made small from there: thin words fall apart otherwise)
    Loader {                                    // (at its screen's size, made small)
        active: view.there
        source: view.there ? Things.url(view.face) : ""
        width: view.g ? view.g.w : 0; height: view.g ? view.g.h : 0
        anchors.centerIn: parent
        scale: view.g && view.g.h ? Math.max(view.width / view.g.w, view.height / view.g.h) : 1
        layer { enabled: view.there && view.small; smooth: true; mipmap: true; textureSize: view.drawn }
        onLoaded: {
            item.still = true
            item.small = Qt.binding(() => view.small)
            if (item.desk !== undefined) item.desk = !view.lock
            if (!view.lock && item.dateStyle !== undefined) item.dateStyle = Qt.binding(() => view.c.get("desk.clock.date"))
            item.d = Qt.binding(() => Object.assign({}, view.g, { place: view.g.places[view.face.key], near: (view.g.masks || {})[view.face.key] || "", size: 1, options: Prefs.optionsOf(view.face) }))
            item.now = Qt.binding(() => view.now)
        }
    }
}
