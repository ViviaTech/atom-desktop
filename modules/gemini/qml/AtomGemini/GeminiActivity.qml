import QtQuick
import QtCore
import Rice

// Live Antigravity / Gemini activity from two zero-polling event-driven sources:
//   1. Native Antigravity hooks: ~/.cache/gemini/activity.json (written by bin/gemini-hook.sh)
//   2. T3 Code live run state:   watches ~/.t3/userdata/statev2.sqlite-wal via Atom.Native FileWatch
//      and queries bin/t3-activity.py (read-only SQLite) after the WAL changed. Every provider's agents write to that file, many
//      times a second while one works: a program is started for it once in 2.5 s at most while a run goes on, in 1.5 s while none does.
// Drives the soft quadrupole gravity waves around the Gemini star while Gemini/Antigravity works.
Item {
    id: ga
    visible: false

    property bool active: true                  // somebody can see it: else nothing is asked, and once as it's seen again
    property var last: null                     // {event, tool, model, ts} from hook
    property bool t3Running: false              // true while T3 Code has an active antigravity run
    property real now: Date.now() / 1000
    readonly property string homeDir: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "")
    readonly property string cacheDir: String(StandardPaths.writableLocation(StandardPaths.GenericCacheLocation)).replace(/^file:\/\//, "")
    readonly property real age: last ? Math.max(0, now - Number(last.ts || 0)) : 1e9

    readonly property string hookActivity: {
        if (!last || age > 6 * 3600) return ""
        const e = String(last.event || "")
        if (e === "stop") return age < 10 ? "done" : "idle"
        if (e === "end" || age > 150) return "idle"
        if (e === "pre" || e === "start") return "thinking"
        if (e === "post" || e === "tool") return "working"
        return "idle"
    }
    readonly property bool hookWorking: hookActivity === "thinking" || hookActivity === "working"
    readonly property bool working: t3Running || hookWorking
    readonly property string activity: t3Running ? "working" : hookActivity
    readonly property string tool: last && hookWorking ? String(last.tool || "") : ""
    readonly property string model: last ? String(last.model || "") : ""

    // 1. Native hooks cache
    WatchedJson {
        id: file
        path: ga.cacheDir + "/gemini/activity.json"
        active: ga.active
        onChanged: if (file.value && file.value.ts) { ga.now = Date.now() / 1000; ga.last = file.value }
    }
    Timer {
        interval: ga.age < 30 ? 2000 : 15000
        running: ga.active && ga.hookActivity !== "" && ga.hookActivity !== "idle"
        repeat: true
        onTriggered: ga.now = Date.now() / 1000
    }

    // 2. T3 Code live run state (event-driven via FileWatch on statev2.sqlite-wal; zero polling when idle)
    property bool probing: false
    property bool probeAgain: false
    property real lastProbeMs: 0
    RiceShell {
        id: sh
        onNewData: (source, data) => {
            if (source.indexOf("#t3act") >= 0) {
                ga.probing = false
                const out = String(data["stdout"] ?? "").trim()
                if (out) {
                    try {
                        const r = JSON.parse(out)
                        ga.t3Running = Number(r.running || 0) > 0
                    } catch (e) {}
                }
                if (ga.probeAgain) {
                    ga.probeAgain = false
                    ga.plan()
                }
            }
            disconnectSource(source)
        }
    }
    function probeT3() {
        if (!active) return
        if (probing) { probeAgain = true; return }
        probing = true
        lastProbeMs = Date.now()
        sh.connectSource('python3 "$HOME/.config/plasma-rice/modules/gemini/bin/t3-activity.py" antigravity #t3act')
    }
    // Something was written: look a moment later, or when it's time again. What's written after a look is looked at too (the next one is
    // planned at once), so neither a start nor an end is missed.
    readonly property int gap: t3Running ? 2500 : 1500
    property real wroteMs: 0
    function scheduleProbe() {
        if (!active) return
        wroteMs = Date.now()
        quiet.restart()
        plan()
    }
    function plan() {
        if (!active || due.running) return
        due.interval = Math.max(250, Math.min(gap, lastProbeMs + gap - Date.now()))
        due.start()
    }
    Timer { id: due; onTriggered: ga.probeT3() }
    // it has gone quiet: once more, if the last look came right on top of the last words
    Timer { id: quiet; interval: 1200; onTriggered: if (ga.lastProbeMs < ga.wroteMs + 250) ga.plan() }

    property QtObject walWatch: null
    property QtObject dbWatch: null
    Component.onCompleted: {
        walWatch = WatchSupport.make(ga)
        if (walWatch) {
            walWatch.path = ga.homeDir + "/.t3/userdata/statev2.sqlite-wal"
            walWatch.changed.connect(ga.scheduleProbe)
        }
        dbWatch = WatchSupport.make(ga)
        if (dbWatch) {
            dbWatch.path = ga.homeDir + "/.t3/userdata/statev2.sqlite"
            dbWatch.changed.connect(ga.scheduleProbe)
        }
        if (active) probeT3()
    }
    onActiveChanged: {
        if (!active) { due.stop(); quiet.stop() }
        else if (Date.now() - lastProbeMs >= gap) probeT3()
        else plan()
    }
}
