import QtQuick
import QtQuick.Window

// tools/lock/sheet.py's renderer: each job's face at its screen's size, saved small.
Window {
    id: win
    visible: true
    width: 64; height: 64
    readonly property string file: Qt.application.arguments[Qt.application.arguments.length - 1]
    property var jobs: []
    property int at: -1
    readonly property var job: at >= 0 && at < jobs.length ? jobs[at] : null
    Item {
        id: stage
        width: win.job ? win.job.d.w : 1
        height: win.job ? win.job.d.h : 1
        Image { anchors.fill: parent; source: win.job ? win.job.d.picture : ""; fillMode: Image.PreserveAspectCrop; cache: false }
        Loader { id: face; anchors.fill: parent }
    }
    function next() {
        at += 1
        if (at >= jobs.length) { console.warn("SHEET done"); Qt.exit(0); return }
        face.setSource(job.url, { d: job.d, weather: job.weather, now: new Date(2026, 11, 22, job.hh, job.mm, 20), still: !job.come,
                                  away: job.away !== false })
        if (face.status !== Loader.Ready) { console.warn("SHEET failed", job.url); Qt.exit(1); return }
        shot.interval = job.come ? Math.max(30, job.come) : 120
        shot.restart()
    }
    Timer {
        id: shot
        onTriggered: stage.grabToImage(r => { r.saveToFile(win.job.out); win.next() }, Qt.size(win.job.pw, win.job.ph))
    }
    Component.onCompleted: {
        const x = new XMLHttpRequest()
        x.open("GET", "file://" + file, false)
        x.send()
        jobs = JSON.parse(x.responseText)
        Qt.callLater(next)
    }
}
