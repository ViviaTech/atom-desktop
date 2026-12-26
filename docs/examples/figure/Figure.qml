import QtQuick
import Atom
import Rice

// Something on the desktop's clock. It fills the clock's window and is handed what's below; it stands on a digit, and may
// say something under the time. (docs/ADDONS.md, "On the desktop's clock")
Item {
    id: fig
    property var clockWindow: null              // the clock: its colours (accent, dark), its size (timeSize), setNotice()
    property var desk: null                     // the desktop: pal (the palette), now, weather, player, screenName
    property Item col: null                     // three items whose places add up to the digit's
    property Item timeRow: null
    property Item anchorItem: null
    readonly property var touch: []             // items that take clicks: every other click goes to the desktop
    anchors.fill: parent

    readonly property real unit: clockWindow ? clockWindow.timeSize / 100 : 1
    readonly property real grown: desk ? 0.4 + 0.6 * (desk.now.getHours() * 60 + desk.now.getMinutes()) / 1440 : 0.4
    readonly property color leaf: clockWindow ? clockWindow.accent : "#7fb069"

    Item {
        visible: !!fig.col && !!fig.timeRow && !!fig.anchorItem
        x: visible ? fig.col.x + fig.timeRow.x + fig.anchorItem.x + fig.anchorItem.width / 2 : 0
        y: visible ? fig.col.y + fig.timeRow.y + fig.clockWindow.timeSize * 0.2 : 0
        Rectangle { id: stem; width: 2 * fig.unit; height: 34 * fig.unit * fig.grown; radius: width / 2; x: -width / 2; y: -height; color: fig.leaf }
        Repeater {
            model: 3
            Rectangle {
                required property int index
                readonly property bool toLeft: index % 2 === 0
                width: (15 - index * 3) * fig.unit * fig.grown; height: width * 0.46
                radius: height / 2
                x: toLeft ? -width : 0
                y: -stem.height * (0.45 + index * 0.25) - height / 2
                transformOrigin: toLeft ? Item.Right : Item.Left
                rotation: toLeft ? 28 : -28
                color: fig.leaf
            }
        }
    }

    readonly property string words: Prefs.moduleOpt("you.sprout", "words")
    function say() {
        if (clockWindow) clockWindow.setNotice("you.sprout", { active: words !== "", priority: 1, text: words, color: String(leaf) })
    }
    onWordsChanged: say()
    onClockWindowChanged: say()
    Component.onDestruction: if (clockWindow) clockWindow.clearNotice("you.sprout")
}
