pragma ComponentBehavior: Bound
import QtQuick
import Rice

// The sheets of the place you're in and of the parts of it you went into, each over the one it came from. One that's no longer among them
// stays a moment, fading, so there's never a hole where it was: under what takes its place, or over the one you came back to.
Item {
    id: stack
    required property Ui ui
    required property Here c
    required property var host
    property var levels: []                     // from places.js, the last one is on top
    property var kept: ({})                     // key -> level, for the sheets there are
    property var last: ({})                     // ... and for the one on its way out
    property bool first: true                   // nothing lay here: what comes waits for the names to be gone
    readonly property string upper: stack.levels.length ? stack.levels[stack.levels.length - 1].key : ""
    readonly property Item front: {
        stack.upper; all.count; stack.turn
        for (let i = all.count - 1; i >= 0; i--) { const s = all.itemAt(i); if (s && s.key === stack.upper) return s }
        return null
    }
    property int turn: 0

    onLevelsChanged: stack.sync()
    Component.onCompleted: stack.sync()
    function sync() {
        const kept = {}, was = stack.kept, now = stack.levels.map(l => l.key), had = Object.keys(was)
        for (const l of stack.levels) kept[l.key] = l
        const left = had.length ? had[had.length - 1] : ""
        stack.first = !had.length
        stack.kept = kept
        if (left && !(left in kept)) {
            stack.last = { key: left, level: was[left], over: now.length > 0 && left.indexOf(now[now.length - 1] + "/") === 0 }
            out.restart()
        } else if (stack.last.key && stack.last.key in kept) stack.last = ({})
        const g = stack.last.key
        keys.sync(!g ? now : stack.last.over ? now.concat([g]) : [g].concat(now))
        stack.turn++
    }
    Timer { id: out; interval: stack.ui.ms(170); onTriggered: { stack.last = ({}); keys.sync(stack.levels.map(l => l.key)); stack.turn++ } }
    KeyedList { id: keys }
    Repeater {
        id: all
        model: keys
        Sheet {
            required property string key
            required property int index
            readonly property int nth: stack.levels.findIndex(l => l.key === key)
            width: stack.width
            ui: stack.ui; c: stack.c; host: stack.host
            room: stack.height
            level: stack.kept[key] || (stack.last.key === key ? stack.last.level : null) || was
            property var was: ({ key: "", at: [], name: "", groups: [] })
            Component.onCompleted: if (stack.kept[key]) was = stack.kept[key]
            gone: nth < 0
            back: gone && stack.last.over === true
            late: stack.first
            under: nth < 0 ? 0 : stack.levels.length - 1 - nth
            over: under > 0 && stack.front ? stack.front.full : 0
        }
    }
}
