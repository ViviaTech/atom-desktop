pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// The launcher's styles, each drawn in a few strokes: a page of apps, or what you use most round one in the middle.
CardsRow {
    id: row
    cards: row.c.answers(row.option).map(a => ({ id: a[0], name: a[1], line: (row.c.thing("launcher", a[0]) || {}).line || row.option.line }))
    across: 2
    shape: 0.44
    onPicked: card => row.set(card.id)
    picture: Rectangle {
        id: pic
        property var card: ({})
        property bool lit: false
        readonly property bool round: pic.card.id === "atom"
        radius: row.ui.d(15)
        color: row.ui.g1
        Grid {
            visible: !pic.round
            anchors.centerIn: parent
            columns: 4
            spacing: row.ui.d(9)
            Repeater { model: 8; Rectangle { required property int index; width: row.ui.d(25); height: width; radius: row.ui.d(8); color: index === 1 ? row.ui.pal.primary : C.alpha(row.ui.ink, 0.36) } }
        }
        Item {
            visible: pic.round
            anchors.centerIn: parent
            width: row.ui.d(100); height: width
            rotation: pic.lit ? 40 : 0
            Behavior on rotation { NumberAnimation { duration: row.ui.ms(700); easing.type: Easing.OutCubic } }
            Rectangle { anchors { fill: parent; margins: row.ui.d(9) } radius: width / 2; color: "transparent"; border { width: row.ui.d(1.5); color: C.alpha(row.ui.ink, 0.2) } }
            Rectangle { anchors.centerIn: parent; width: row.ui.d(34); height: width; radius: width / 2; color: row.ui.pal.primary }
            Repeater {
                model: 7
                Rectangle {
                    required property int index
                    readonly property real a: index / 7 * 2 * Math.PI - Math.PI / 2
                    width: row.ui.d(18); height: width; radius: width / 2
                    x: parent.width / 2 + Math.cos(a) * row.ui.d(41) - width / 2; y: parent.height / 2 + Math.sin(a) * row.ui.d(41) - height / 2
                    color: C.alpha(row.ui.ink, 0.42)
                }
            }
        }
    }
}
