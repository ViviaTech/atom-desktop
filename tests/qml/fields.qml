import QtQuick
import QtQuick.Window

// Whole screens of Atom's opaque materials in small, for tests/test_materials.py to measure how text reads on them:
// a column per palette, a row per material, each cell a screen of its own (the material's whole field in it).
// Material comes from THIS file's folder, as in materials.qml.
//   qml6 <folder>/fields.qml -- <out.png> <palettes: JSON [{light, base, high, a, b, c}]> <id,id,...>
Window {
    id: win
    readonly property var args: Qt.application.arguments.slice(Qt.application.arguments.indexOf("--") + 1)
    readonly property var pals: JSON.parse(win.args[1])
    readonly property var mats: win.args[2].split(",")
    width: win.pals.length * 160; height: win.mats.length * 100
    visible: true
    color: "black"
    component Pal: QtObject {
        property var given
        readonly property var values: ({})
        readonly property bool light: given.light
        readonly property color surfaceLowest: given.base
        readonly property color surfaceHigh: given.high
        readonly property color primary: given.a
        readonly property color secondary: given.b
        readonly property color tertiary: given.c
    }
    Repeater {
        model: win.pals.length * win.mats.length
        Item {
            id: cell
            required property int index
            x: (index % win.pals.length) * 160; y: Math.floor(index / win.pals.length) * 100
            width: 160; height: 100
            Pal { id: own; given: win.pals[cell.index % win.pals.length] }
            Material {
                anchors.fill: parent
                material: win.mats[Math.floor(cell.index / win.pals.length)]
                pal: own
                screenPos: Qt.point(0, 0)
                screenSize: Qt.size(160, 100)
            }
        }
    }
    Timer {
        interval: 800
        running: true
        onTriggered: win.contentItem.grabToImage(r => { r.saveToFile(win.args[0]); Qt.quit() })
    }
    Timer { interval: 20000; running: true; onTriggered: { console.warn("fields: timed out"); Qt.quit() } }
}
