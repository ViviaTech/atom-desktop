pragma Singleton
import QtQuick
import Atom
import Rice

// The timer itself: one for the whole desktop, so the panel, the switch and whatever else this add-on brings all say the same.
// It goes by the clock and not by counting, so it's right after the computer slept too.
Item {
    id: focus
    readonly property int minutes: Prefs.moduleOpt("you.focus", "minutes")
    property double from: 0
    property double until: 0                            // when it's over, ms (0: it isn't running)
    property double now: Date.now()
    readonly property bool running: until > 0
    readonly property int remains: running ? Math.max(0, Math.ceil((until - now) / 1000)) : minutes * 60       // seconds
    readonly property real gone: running ? Math.min(1, (now - from) / (until - from)) : 0                    // 0..1
    property bool watched: false                        // somebody is looking: only then every second counts

    function start(m) { now = from = Date.now(); until = from + (m || minutes) * 60000 }
    function more(m) { until += m * 60000 }
    function stop() { until = 0 }

    Timer {
        running: focus.running
        repeat: true
        interval: Math.max(50, Math.min(focus.watched ? 1000 : 20000, focus.until - focus.now))
        onTriggered: {
            focus.now = Date.now()
            if (focus.now < focus.until) return
            const m = Math.round((focus.until - focus.from) / 60000)
            focus.stop()
            sh.exec("focus", ["notify-send", "--app-name=Focus timer", "--icon=chronometer", "Time's up", "That was " + m + " minutes. Look out of the window for a bit."])
        }
    }
    RiceShell { id: sh }
}
