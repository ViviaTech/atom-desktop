import QtQuick
import Atom
import Rice
import "../look"

// A small picture of the screen looked at: its wallpaper, with whatever is drawn over it.
Item {
    id: bare
    required property var host
    property var card: ({})
    property real radius: host.d(15)
    property real unit: width / 190
    property url picture: host.c.model.pic(host.c.shown.thumb)
    property real veil: 0
    default property alias over: on.data
    RoundImage { anchors.fill: parent; radius: bare.radius; shadow: false; source: bare.picture; sourceWidth: 420; fill: C.alpha(bare.host.shownPal.surfaceLowest, 0.7) }
    Rectangle { anchors.fill: parent; radius: bare.radius; color: C.alpha(bare.host.shownPal.surfaceLowest, bare.veil) }
    Item { id: on; anchors { fill: parent; margins: 1 } clip: true }
}
