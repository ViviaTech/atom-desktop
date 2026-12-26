import QtQuick
import Atom
import Rice
import "../../announce.js" as Say

// The volume and brightness pop-up as it's set, for the Customize page's picture (the real one: AnnounceWindow.qml).
SheetContent {
    id: self
    middle: true
    implicitWidth: line.implicitWidth
    implicitHeight: line.implicitHeight
    AnnounceLine { id: line; anchors.fill: parent; pal: self.pal; ui: self.ui; n: Say.KNOWN.volumeChanged(55, 100); number: Announce.number }
}
