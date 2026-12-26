import QtQuick
import Atom
import Rice

// Pictures from wallhaven (bin/wallhaven.py): a search, what it found (shaped for the screen that's changed, none of yours), and fetching one.
Item {
    id: on
    visible: false
    required property Choices c
    property string asked: ""                   // what was looked for last
    property var found: []                      // [{ id, url, thumb: a copy of it here, res, fav }]
    property string state_: ""                  // "" | "busy" | "empty" | "error"
    property var fetched: ({})                  // { id: "busy", or where it is now }
    property string wants: ""                   // the one pressed last: it goes on once it's here
    signal got(string path)

    // what was looked for before, newest first, then a few ideas
    WatchedJson { id: before; path: on.c.home + "/.cache/rice/wallhaven-asked.json" }
    readonly property var recent: Array.isArray(before.value) ? before.value.slice(0, 4) : []
    readonly property var ideas: ["night city", "rain", "cozy", "sunset", "mountains", "stars", "minimal", "cyberpunk", "autumn", "lake"].filter(q => on.recent.indexOf(q) < 0).slice(0, 10 - on.recent.length)

    readonly property var script: ["python3", on.c.home + "/.config/plasma-rice/bin/wallhaven.py"]
    function look(q, more) {
        q = String(q || "").trim()
        if (on.state_ === "busy") return
        if (!more) { on.asked = q; on.found = [] }
        on.state_ = "busy"
        sh.exec("browse", on.script.concat(["--browse", "--screen", on.c.shown.name], more && on.found.length ? ["--skip", on.found.map(r => r.id).join(",")] : [], ["24", q]))
    }
    function fetch(it) {
        const is = on.fetched[it.id]
        on.wants = it.id
        if (is === "busy") return
        if (is) { on.got(is); return }
        if (Shell.debug) { console.warn("ATOM customize run get", it.url); return }
        on.mark(it.id, "busy")
        on.coming = Object.assign({}, on.coming, { ["#get " + sh.exec("get", on.script.concat(["--get", it.url]))]: it.id })
    }
    property var coming: ({})                   // which command fetches which
    function mark(id, v) { const a = Object.assign({}, on.fetched); if (v) a[id] = v; else delete a[id]; on.fetched = a }
    RiceShell {
        id: sh
        onNewData: (source, data) => {
            let d = null
            try { d = JSON.parse(String(data["stdout"] || "")) } catch (e) { }
            if (source.indexOf("#browse") >= 0) {
                const have = on.found.map(r => r.id), some = d ? d.picks.filter(p => have.indexOf(p.id) < 0) : []
                on.found = on.found.concat(some)
                on.state_ = !d ? "error" : some.length ? "" : "empty"
                if (d && !on.asked) on.asked = d.query
            } else if (source.indexOf("#get") >= 0) {
                const saved = d && d.saved ? d.saved[0] || "" : "", id = on.coming[source.slice(source.lastIndexOf("#"))]
                on.mark(id, saved)
                if (!saved) on.state_ = "error"
                else if (id === on.wants) on.got(saved)
            }
            disconnectSource(source)
        }
    }
}
