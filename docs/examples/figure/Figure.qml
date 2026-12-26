import QtQuick
import Atom
import Rice

// Something on a widget of the desktop. It covers the widget's window and is handed what's in qml/Atom/desk/DeskFigure.qml: `spot`
// is the edge it stands on (the top of a digit, on a clock), `widget` the one it's on. (docs/ADDONS.md, "On the desktop")
DeskFigure {
    id: fig
    readonly property real grown: desk ? 0.4 + 0.6 * (desk.now.getHours() * 60 + desk.now.getMinutes()) / 1440 : 0.4
    readonly property color leaf: widget ? widget.accent : "#7fb069"

    Item {
        visible: fig.spot.width > 0
        x: fig.spot.x + fig.spot.width / 2
        y: fig.spot.y
        Rectangle { id: stem; width: 2 * fig.u; height: 34 * fig.u * fig.grown; radius: width / 2; x: -width / 2; y: -height; color: fig.leaf }
        Repeater {
            model: 3
            Rectangle {
                required property int index
                readonly property bool toLeft: index % 2 === 0
                width: (15 - index * 3) * fig.u * fig.grown; height: width * 0.46
                radius: height / 2
                x: toLeft ? -width : 0
                y: -stem.height * (0.45 + index * 0.25) - height / 2
                transformOrigin: toLeft ? Item.Right : Item.Left
                rotation: toLeft ? 28 : -28
                color: fig.leaf
            }
        }
    }

    // what it has to say, under the time of the clock it's on
    readonly property string words: Prefs.moduleOpt("you.sprout", "words")
    function tell() {
        if (!widget) return
        if (words) widget.say("you.sprout", { priority: 1, text: words, color: String(leaf) })
        else widget.hush("you.sprout")
    }
    onWordsChanged: tell()
    onWidgetChanged: tell()
    Component.onDestruction: if (widget) widget.hush("you.sprout")
}
