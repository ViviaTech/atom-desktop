import QtQuick
import QtQuick.Window

// Atom Material fading to a new wallpaper (qml/Atom/Material.qml), for tests/test_materials.py: Clear (the sharp
// wallpaper) on picture a, then b (it fades in), and halfway through, c (the fade starts again from what's on
// screen). Every step is a grab saved as NN-tag-tT-nN.png (T: the top layer's fade, N: layers in use).
//   qml6 -I <folder> <folder>/material_fade.qml -- <a.png> <b.png> <c.png> <outdir>
Window {
    id: win
    readonly property var args: Qt.application.arguments.slice(Qt.application.arguments.indexOf("--") + 1)
    width: 240; height: 120
    visible: true
    color: "black"

    QtObject {
        id: fakePal
        property var values: ({ _wallFit: win.args[0], _wallFade: { ms: 1600, curve: "Linear" } })
        property bool light: false
        property color surfaceLowest: "#0b0c12"
        property color surfaceHigh: "#2a2c3a"
        property color primary: "#7aa2f7"
        property color secondary: "#bb9af7"
        property color tertiary: "#e79182"
    }
    Material {
        id: mat
        anchors.fill: parent
        material: win.args.length > 4 ? win.args[4] : "none"
        pal: fakePal
        screenSize: Qt.size(win.width, win.height)
    }

    property int n: 0
    property string phase: "a"          // a: waiting for a; b: fading to b; c: fading to c
    function to(pic) { fakePal.values = { _wallFit: pic, _wallFade: { ms: 1600, curve: "Linear" } } }
    function grab(tag, then) {
        const t = mat.front ? mat.front.t.toFixed(3) : "x"
        const name = ("0" + win.n).slice(-2) + "-" + tag + "-t" + t + "-n" + mat.count + ".png"
        win.n += 1
        win.contentItem.grabToImage(r => { r.saveToFile(win.args[3] + "/" + name); then() })
    }
    Timer {
        id: step
        interval: 30
        running: true
        repeat: false
        onTriggered: {
            const f = mat.front
            if (win.phase === "a") {
                if (f && f.started && f.t >= 1)
                    win.grab("a", () => { win.phase = "b"; win.to(win.args[1]); step.start() })
                else
                    step.start()
            } else if (win.phase === "b") {
                if (mat.count > 1 && f.started && f.t >= 0.45) {
                    // halfway: c comes; what's on screen must not move
                    win.grab("pre", () => { win.phase = "c"; win.to(win.args[2]); win.grab("post", () => step.start()) })
                } else {
                    win.grab("b", () => step.start())
                }
            } else if (win.phase === "c") {
                if (mat.count === 1 && f.started && f.t >= 1)
                    win.grab("end", () => Qt.quit())
                else
                    win.grab("c", () => step.start())
            }
        }
    }
    Timer { interval: 20000; running: true; onTriggered: { console.warn("material_fade: timed out in " + win.phase); Qt.quit() } }
}
