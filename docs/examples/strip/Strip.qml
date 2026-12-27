import QtQuick
import Atom
import Rice

// Something in the app drawer, the band along an edge of every screen. It draws as if that were the top edge: Atom makes it as wide
// as the edge is long and as high as the band, over it and over fullscreen windows; clicks go through it. (docs/ADDONS.md, "In the
// app drawer")
Item {
    id: line
    property var screenObj: null                // the screen it's on: name, width ...
    property real stripH: 0                     // how high the strip is
    property bool fullscreen: false             // something covers the screen: this is over it
    property var pal: null                      // the screen's palette
    property bool overlayVisible: !fullscreen && gone > 0       // (while this is false Atom shows nothing of it: a game runs as if it weren't there)

    readonly property real from: Prefs.moduleOpt("you.daylight", "from")
    readonly property real to: Prefs.moduleOpt("you.daylight", "to")
    property date now: new Date()
    readonly property real gone: Math.max(0, Math.min(1, (now.getHours() + now.getMinutes() / 60 - from) / (to - from)))
    Timer { interval: 60000; repeat: true; running: true; onTriggered: line.now = new Date() }

    Rectangle {
        y: line.stripH - height
        width: line.width * line.gone
        height: 1.5
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: line.pal ? line.pal.primary : "white" }
        }
    }
}
