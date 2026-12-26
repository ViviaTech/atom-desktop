import QtQuick
import QtQuick.Window
import Atom

// The desk's clock (plasmoids/com.viviatech.desk ClockWindow.qml), offscreen. The test (tests/test_desk_clock.py)
// copies ClockWindow.qml and Weather.js beside this file with stand-ins: a plain transparent DeskWindow (the
// real one is a layer-shell window) and an Atom module holding only Prefs (desk.backing, desk.date from the
// arguments). Saves the clock's window (the test lays it over the wallpaper) and prints "clock <json>": what it kept,
// where the text lies (all of it, the time, the date), the date's text, the backing, the depth effect.
// <depth.json>: the palette's `_depth` (atom/depth.py), or "" for none. <notice>: a notice's text, or "" for none.
//   qml6 -I <folder> <folder>/desk_clock.qml -- <layout.json> <wall.png> <frost.jpg> <W> <H> <backing> <clock.png> <depth.json>
//        <date> <notice>
Window {
    id: win
    readonly property var args: Qt.application.arguments.slice(Qt.application.arguments.indexOf("--") + 1)
    property var lay: null
    property var dep: null
    width: Number(args[3]); height: Number(args[4])
    visible: false          // (the screen: only its size matters, the clock is a window of its own)
    QtObject {
        id: desk
        property var lay: win.lay
        property var pal: QtObject {
            property var values: ({ _glassFull: win.args[2], _depth: win.dep })
            property color primary: "#7aa2f7"
            property color red: "#f7768e"
            property color orange: "#ff9e64"
        }
        property var desk: ({ theme: "dusk", media: false })
        property var figures: []
        property date now: new Date(2026, 11, 17, 19, 36)
        property var weather: ({ now: { code: 3, day: true, temp: 14 },
                                 hours: [{ h: "20", code: 3, day: false, temp: 13 }, { h: "21", code: 61, day: false, temp: 12 },
                                         { h: "22", code: 61, day: false, temp: 12 }, { h: "23", code: 2, day: false, temp: 11 }] })
        property var player: null
        property string screenName: "Test-0"
    }
    Loader {
        id: clock
        active: win.lay !== null
        sourceComponent: ClockWindow {
            d: desk
            modelData: ({ name: "Test-0", width: win.width, height: win.height })
        }
    }
    Component.onCompleted: {
        Prefs.set = { "desk.backing": win.args[5], "desk.date": win.args[8] || "auto" }
        function read(f) {
            const xhr = new XMLHttpRequest()
            xhr.open("GET", "file://" + f, false)
            xhr.send()
            return JSON.parse(xhr.responseText)
        }
        if (win.args[7]) win.dep = read(win.args[7])
        win.lay = read(win.args[0])
        if (win.args[9]) Qt.callLater(() => { if (clock.item) clock.item.setNotice("test", { active: true, text: win.args[9], priority: 1 }) })
    }
    Timer {
        interval: 1600
        running: true
        onTriggered: {
            const c = clock.item
            if (!c) {               // (inputs unread or ClockWindow failed: fail now, not at the test's timeout)
                console.warn("clock: no ClockWindow (layout read: " + (win.lay !== null) + ")")
                Qt.exit(1)
                return
            }
            function rect(r) { return { x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height) } }
            console.log("clock " + JSON.stringify({ stacked: c.stacked, kept: c.kept, backed: c.backed, timeSize: c.timeSize,
                                                    depth: c.depthMode, area: rect(c.textArea),
                                                    time: rect(c.rowRect(c.rows[0])), date: rect(c.rowRect(c.rows[1])),
                                                    dateText: c.rows[1].visible ? c.rows[1].text : "",
                                                    box: { x: c.x, y: c.y, w: c.width, h: c.height } }))
            c.contentItem.grabToImage(res => { res.saveToFile(win.args[6]); Qt.quit() })
        }
    }
}
