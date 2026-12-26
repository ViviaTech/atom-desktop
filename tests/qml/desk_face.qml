import QtQuick
import QtQuick.Window
import Atom

// The desk's clock as a face of the lock screen's (plasmoids/com.viviatech.desk FaceWindow.qml), offscreen; how it's staged:
// tests/test_desk_clock.py. The job (a JSON file) is { clock: the palette's `_clock`, shots, out }: for each shot what
// it holds is set ({ time: [h, m], date: settings desk.date, music, figure: true (the test's own, in its home's addons.json), still: false = no way in, clock: another
// `_clock`, gone: true, wait: ms }), then "face <json>" says how it stands and the window is saved to <out><n>.png.
Window {
    id: win
    readonly property var job: {
        const xhr = new XMLHttpRequest()
        xhr.open("GET", "file://" + Qt.application.arguments[Qt.application.arguments.length - 1], false)
        xhr.send()
        return JSON.parse(xhr.responseText)
    }
    property int at: -1
    width: job.clock.d.w; height: job.clock.d.h
    visible: false
    QtObject {
        id: desk
        property var lay: ({ clock: { x: 0, y: 0, w: 480, h: 216 } })
        property var clock: win.job.clock
        property string broken: ""
        property var pal: QtObject {
            property color primary: win.job.clock.d.primary
            property color red: "#f7768e"
            property color orange: "#ff9e64"
        }
        property var desk: ({ media: false })
        property var figures: []
        property date now: new Date(2026, 11, 17, 19, 36)
        property var weather: ({ now: { code: 3, day: true, temp: 14 }, updated: new Date(2026, 11, 17, 19, 0).getTime() / 1000, hours: [] })
        property var player: null
        property string screenName: "Test-0"
    }
    Loader {
        id: face
        sourceComponent: FaceWindow { d: desk; modelData: ({ name: "Test-0", width: win.width, height: win.height }) }
    }
    function next() {
        at += 1
        if (at >= job.shots.length) { Qt.quit(); return }
        const s = job.shots[at]
        if (s.time) desk.now = new Date(2026, 11, 17, s.time[0], s.time[1])
        if (s.date) Prefs.set = Object.assign({}, Prefs.set, { "desk.date": s.date })
        if (s.music) desk.player = { present: true, track: s.music, artist: "" }
        if (s.figure) desk.figures = ["test"]
        if (s.clock) desk.clock = s.clock
        if (s.gone) desk.clock = null
        shot.interval = s.wait || 2600
        shot.restart()
    }
    Timer {
        id: shot
        onTriggered: {
            const f = face.item
            if (!f) { console.warn("face: FaceWindow failed"); Qt.exit(1); return }
            const it = f.it
            const flat = r => r ? { x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height) } : null
            console.log("face " + JSON.stringify({ box: f.box, shown: f.shown, broken: desk.broken, line: it ? it.line : "", date: it ? it.date : "",
                time: it ? it.hh + it.mm : "", turn: it && it.turn !== undefined ? Math.round(it.turn * 10) / 10 : null,
                perch: it ? flat(it.perch) : null, areas: (f.inputAreas || []).map(flat), message: it && it.noticeItem ? it.noticeItem.text : "",
                ink: it && it.place ? it.place.ink : "", right: f.right }))
            f.contentItem.grabToImage(res => { res.saveToFile(win.job.out + win.at + ".png"); win.next() })
        }
    }
    Component.onCompleted: Qt.callLater(next)
}
