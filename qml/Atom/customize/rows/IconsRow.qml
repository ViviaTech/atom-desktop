pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// The icon sets there are, each by four of its own.
CardsRow {
    id: row
    cards: row.c.iconThemes.map(t => ({ id: t.id, name: t.name, line: t.missing ? "It needs the Papirus icons: install the Papirus icon theme first." : t.atoms ? "Papirus, with folders in the wallpaper's colour." : "", samples: t.samples, missing: t.missing }))
    across: 3
    shape: 0.56
    onPicked: card => { if (!card.missing) row.set(card.id) }
    picture: Rectangle {
        id: pic
        property var card: ({})
        radius: row.ui.d(15)
        color: row.ui.g1
        opacity: pic.card.missing ? 0.4 : 1
        Row {
            anchors.centerIn: parent
            spacing: row.ui.d(8)
            Repeater { model: pic.card.samples || []; Image { required property string modelData; width: row.ui.d(31); height: width; sourceSize: Qt.size(2 * width, 2 * width); source: "file://" + modelData; asynchronous: true; fillMode: Image.PreserveAspectFit } }
        }
    }
}
