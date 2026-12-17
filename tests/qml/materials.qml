import QtQuick
import QtQuick.Window

// Atom's materials (qml/Atom/Material.qml + qml/Atom/materials/), each field material once over a striped "window"
// behind, saved for tests/test_materials.py to measure. Material comes from THIS file's folder (the test copies
// it and its .qsb beside this file, with a stand-in Prefs): `import Atom` loads every Atom singleton, and some
// need Plasma (CI has none).
//   qml6 <folder>/materials.qml -- <frost.png> <wall.png> <out.png> [id,id,...: the materials, a cell each]
Window {
    id: win
    readonly property var args: Qt.application.arguments.slice(Qt.application.arguments.indexOf("--") + 1)
    readonly property var mats: win.args.length > 3 ? win.args[3].split(",") : ["solid", "satin", "aurora", "matte", "none", "clear"]
    width: 600; height: 200
    visible: true
    color: "black"
    // what lies behind: black and white stripes (a window full of text)
    Rectangle { anchors.fill: parent; color: "black" }
    Repeater {
        model: 60
        Rectangle { x: index * 10; width: 5; height: win.height; color: "white" }
    }
    QtObject {
        id: fakePal
        property var values: ({ _glassFull: win.args[0], _wallFit: win.args[1] })
        property bool light: false
        property color surfaceLowest: "#0b0c12"
        property color surfaceHigh: "#2a2c3a"
        property color primary: "#7aa2f7"
        property color secondary: "#bb9af7"
        property color tertiary: "#e79182"
    }
    // one cell per material, all cut from the same 600 x 200 "screen"
    Repeater {
        model: win.mats
        Material {
            required property int index
            required property string modelData
            x: index * 100 + 5; y: 20
            width: 90; height: 160
            material: modelData
            pal: fakePal
            screenPos: Qt.point(x, y)
            screenSize: Qt.size(win.width, win.height)
            radius: 14
            veil: modelData === "clear" ? 0.5 : 0
            rimAlpha: 0.5
            sheen: 0.06
        }
    }
    Timer {
        interval: 800
        running: true
        onTriggered: win.contentItem.grabToImage(r => { r.saveToFile(win.args[2]); Qt.quit() })
    }
    Timer { interval: 20000; running: true; onTriggered: { console.warn("materials: timed out"); Qt.quit() } }
}
