import QtQuick
import "../../plasmoids/com.viviatech.sysstats/contents/ui"

// The system rings' GPU reader (Gpus.qml) against tests/test_gpus.py's fake machines. The plan (the argument after
// --) lists cases: each a machine's root, atom/gpus.py's `find` for it and steps ({wait, eager, write, mark, dump}).
// Prints "smi <case> <ids>" for every nvidia-smi asked, "dump <case> <json>" for the GPUs as read, "mark <case> <x>".
Item {
    id: t
    property var plan: []
    property int index: -1
    property var current: null
    property int step: 0

    function get(path, done) {
        const x = new XMLHttpRequest()
        x.onreadystatechange = () => { if (x.readyState === XMLHttpRequest.DONE) done(x.status === 200 ? x.responseText : "") }
        x.open("GET", "file://" + path)
        x.send()
    }
    function put(path, text) {
        const x = new XMLHttpRequest()
        x.open("PUT", "file://" + path)
        x.send(text)
    }

    Gpus {
        id: g
        found: null
        memo: ({})
        interval: 100
        onSmi: argv => {
            const ids = argv[argv.indexOf("-i") + 1].split(",")
            console.warn("smi " + t.current.name + " " + ids.join(","))
            let out = "", left = ids.length
            for (const id of ids)
                t.get(t.current.root + "/smi/" + id + ".csv", text => {
                    out += text
                    if (--left === 0) Qt.callLater(() => g.takeSmi(out))
                })
        }
        onLost: console.warn("lost " + t.current.name)
    }

    function next() {
        t.index++
        if (t.index >= t.plan.length) { console.warn("done"); Qt.quit(); return }
        t.current = t.plan[t.index]
        t.step = 0
        g.running = false
        g.eager = false
        g.memo = ({})
        g.found = t.current.found
        g.running = true
        t.runStep()
    }
    function runStep() {
        if (t.step >= t.current.steps.length) { t.next(); return }
        const s = t.current.steps[t.step++]
        if (s.eager !== undefined) g.eager = s.eager
        if (s.write) t.put(s.write.path, s.write.text)
        if (s.mark) console.warn("mark " + t.current.name + " " + s.mark)
        pause.after = s
        pause.interval = s.wait || 1
        pause.start()
    }
    Timer {
        id: pause
        property var after: null
        onTriggered: {
            if (pause.after && pause.after.dump)
                console.warn("dump " + t.current.name + " " + JSON.stringify({
                    list: g.list, load: g.load, busiest: g.busiest ? g.busiest.id : null, readable: g.readable,
                    summary: g.summary(), details: g.list.map(e => g.details(e)),
                    mem: [g.memText(51380224, 8482713600), g.memText(2147483648, 8589934592), g.memText(51380224, 0)] }))
            t.runStep()
        }
    }

    Component.onCompleted: {
        const args = Qt.application.arguments
        t.get(args[args.length - 1], text => { t.plan = JSON.parse(text); t.next() })
    }
}
