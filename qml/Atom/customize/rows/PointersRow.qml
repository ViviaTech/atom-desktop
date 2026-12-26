pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// The pointers installed on this computer, each by its own arrow, and its hand while it's pointed at.
CardsRow {
    id: row
    cards: row.c.pointers.length ? row.c.pointers.map(p => ({ id: p.id, name: p.name, line: p.name + ". " + row.line, pictures: p.pictures })) : row.c.there(row.path).map(a => ({ id: a[0], name: a[1], line: row.line, pictures: {} }))
    across: 4
    shape: 0.62
    onPicked: card => row.set(card.id)
    picture: Rectangle {
        id: pic
        property var card: ({})
        property bool lit: false
        readonly property var of: pic.card.pictures || ({})
        radius: row.ui.d(15)
        color: row.ui.g1
        component Shape: Image {
            property bool shows: true
            property var it: null
            anchors.centerIn: parent
            width: row.ui.d(40); height: width
            source: it ? "file://" + (it.large || it.file) : ""
            sourceSize: Qt.size(3 * width, 3 * height)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            mipmap: true
            opacity: shows ? 1 : 0
            scale: shows ? 1 : 0.8
            Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
            Behavior on scale { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
        }
        Shape { it: pic.of.arrow; shows: !pic.lit || !pic.of.hand }
        Shape { it: pic.of.hand; shows: pic.lit }
    }
}
