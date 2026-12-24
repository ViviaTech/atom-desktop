pragma ComponentBehavior: Bound
import QtQuick
import Rice

// The taskbar editor's hints, on the room's far side: the pad's glyphs or the keys, only for the input in use (none
// for the pointer, which has its buttons). Holding something, they say how to place it.
Item {
    id: hints
    required property var host                  // the EditorWindow
    readonly property var w: hints.host
    anchors.fill: parent
    visible: hints.w.input !== "pointer"
    opacity: hints.w.enter(360, 520)

    readonly property bool pad: hints.w.input === "pad"
    readonly property var items: hints.w.held
        ? (hints.pad ? [["◀ ▶", "move"], ["A", "drop"], ["Y", "remove"], ["B", "put back"]]
                     : [["← →", "move"], ["Enter", "drop"], ["Del", "remove"], ["Esc", "put back"]])
        : (hints.pad ? [["LB RB", "deck"], ["A", "grab"], ["X", "options"], ["Y", "remove"], ["B", "done"]]
                     : [["Tab", "deck"], ["Enter", "grab"], ["Menu", "options"], ["Del", "remove"], ["Ctrl Z", "undo"], ["Esc", "done"]])

    Rectangle {
        anchors.centerIn: row
        width: row.width + hints.w.d(36)
        height: row.height + hints.w.d(18)
        radius: height / 2
        color: hints.w.plate
    }
    Row {
        id: row
        spacing: hints.w.d(26)
        x: hints.w.room.x + (hints.w.room.width - row.width) / 2
        y: hints.w.atTop ? hints.w.room.y + hints.w.room.height - hints.w.farBand / 2 - row.height / 2
                         : hints.w.room.y + hints.w.farBand / 2 - row.height / 2
        Repeater {
            model: hints.items
            delegate: Row {
                id: hint
                required property var modelData
                spacing: hints.w.d(10)
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property bool round: hints.pad && hint.modelData[0].length === 1
                    width: round ? height : glyph.implicitWidth + hints.w.d(18)
                    height: hints.w.d(30)
                    radius: round ? height / 2 : hints.w.d(8)
                    color: hints.w.glass2
                    border.width: 1
                    border.color: hints.w.rim
                    Text {
                        id: glyph
                        anchors.centerIn: parent
                        text: hint.modelData[0]
                        font.family: hints.w.sans
                        font.pixelSize: hints.w.d(13)
                        font.weight: Font.Bold
                        color: hints.w.ink
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: hint.modelData[1]
                    font.family: hints.w.sans
                    font.pixelSize: hints.w.d(14.5)
                    color: hints.w.ink
                }
            }
        }
    }
}
