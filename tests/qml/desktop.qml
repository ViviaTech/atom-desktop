import QtQuick
import QtQuick.Window
import QtTest
import Atom
import Rice

// A whole desktop, offscreen: the wallpaper and every widget of one of atom/desk/show.py's files on it, each in a part of the screen
// of its own as its window is (com.viviatech.desk's WidgetWindow.qml is that with a layer-shell window round it). How it's staged:
// tests/test_desktop.py (which is also what draws a sheet of them: tests/desktop_sheet.py).
//
// The job (a JSON file) is { desktop, palette, picture, weather, now: [h, m], shots, out }. For each shot what it holds is set ({ desktop,
// now, weather, player: { track, artist } | null, over: a widget's id (the pointer is on it), wait: ms }), then "desktop <json>" says how
// each widget stands, and the picture is saved to <out><n>.png.
Window {
    id: win
    readonly property var job: {
        const xhr = new XMLHttpRequest()
        xhr.open("GET", "file://" + Qt.application.arguments[Qt.application.arguments.length - 1], false)
        xhr.send()
        return JSON.parse(xhr.responseText)
    }
    property var said: job.desktop
    property int at: -1
    width: said.screen.w; height: said.screen.h
    visible: true
    RicePalette { id: colours; given: true; values: win.job.palette }
    QtObject {
        id: given_
        readonly property var pal: colours
        property date now: new Date(2026, 11, 17, win.job.now ? win.job.now[0] : 19, win.job.now ? win.job.now[1] : 36)
        property var weather: win.job.weather || null
        property var player: null
        readonly property string theme: win.said.theme || ""
        readonly property var screen: ({ name: win.said.screen.name, w: win.said.screen.w, h: win.said.screen.h, scale: win.said.screen.display.scale })
    }
    Item {
        id: all
        anchors.fill: parent
        Rectangle { anchors.fill: parent; color: "#101218" }
        Image { anchors.fill: parent; source: win.job.picture ? "file://" + win.job.picture : ""; asynchronous: false }
        Repeater {
            id: views
            model: win.said.widgets.filter(e => e.box).map(e => e.id)
            WidgetView {
                id: view
                required property string modelData
                desk: given_
                entry: win.said.widgets.find(e => e.id === modelData) || null
                lines: win.said.widgets.filter(e => e.in === modelData)
                origin: needs ? Qt.point(needs.x, needs.y) : Qt.point(0, 0)
                x: origin.x; y: origin.y
                width: needs ? needs.w : 1; height: needs ? needs.h : 1
                visible: shown
                clip: true
                still: win.job.still === true
            }
        }
    }
    TestCase { id: hand; when: false }          // (a hand for the pointer: a real one never gets here)
    function next() {
        at += 1
        if (at >= job.shots.length) { Qt.quit(); return }
        const s = job.shots[at]
        if (s.now) given_.now = new Date(2026, 11, 17, s.now[0], s.now[1])
        if (s.weather !== undefined) given_.weather = s.weather
        if (s.player !== undefined) given_.player = s.player ? Object.assign({ present: true, playing: true, artUrl: "", artist: "", position: 30, length: 90, canPrev: true, canNext: true, canToggle: true }, s.player) : null
        if (s.desktop) win.said = s.desktop
        const v = s.over ? named(s.over) : null
        if (v) hand.mouseMove(v, v.areas[0].x + v.areas[0].width / 2, v.areas[0].y + v.areas[0].height / 2)
        else hand.mouseMove(all, 1, 1)
        shot.interval = s.wait || 2600
        shot.restart()
    }
    function named(id) {
        for (let i = 0; i < views.count; i++) if (views.itemAt(i).modelData === id) return views.itemAt(i)
        return null
    }
    function flat(r) { return r ? { x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height) } : null }
    // every text in it that shows, in order: what a person reads there
    function texts(it) {
        const out = []
        const walk = (i, seen) => {
            if (!i.visible || i.opacity < 0.05) return
            if (i.text !== undefined && i.font !== undefined && String(i.text) !== "") out.push(String(i.text))
            for (const c of i.children) walk(c)
        }
        walk(it)
        return out
    }
    Timer {
        id: shot
        onTriggered: {
            const out = {}
            for (let i = 0; i < views.count; i++) {
                const v = views.itemAt(i), w = v.widget
                out[v.modelData] = { needs: v.needs, shown: v.shown, areas: v.areas.map(win.flat), aside: v.aside, texts: win.texts(v), standing: v.standing,
                                     perches: v.perches.map(win.flat), notice: w && w.notice ? w.notice.text : "", ink: w ? String(w.ink) : "",
                                     line: w ? w.line : "", turn: w && w.face && w.face.turn !== undefined ? Math.round(w.face.turn * 10) / 10 : null,
                                     plate: w ? win.flat(w.plate) : null, broken: w && w.broken !== undefined ? w.broken : "", shade: v.back }
            }
            console.log("desktop " + JSON.stringify(out))
            all.grabToImage(res => { res.saveToFile(win.job.out + win.at + ".png"); win.next() })
        }
    }
    Component.onCompleted: Qt.callLater(next)
}
