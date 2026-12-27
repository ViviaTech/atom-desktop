import QtQuick
import Atom
import Rice

// What the page does to the desktop, and what it's told there is. Everything it changes is one of rice.py's commands, which wait in one
// queue: one runs at a time, and of a key only the latest waits. What there is comes from `rice.py page`, asked again after each. Under the
// nested tests (Shell.dry) nothing runs: "ATOM customize run <args>" says what would have.
// `target` is the screen being changed, or "all".
// The way back: every command keeps the desktop as it was before it (atom/undo.py; nothing to ask for here). `steps` are the last few,
// oldest first ({ id, what, did, at }), read live from their file; changed(did) says one was made, turned(words, back) what going back came to.
Item {
    id: m
    visible: false
    required property string screenName     // the screen the page is on: the one changed until another is picked
    property string target: screenName      // a screen's name, or "all"
    signal changed(string did)
    signal turned(string words, bool back)
    signal failed(string why)

    // ---- what there is (rice.py page) ----
    property var page: null
    property string told: ""                // (its words: the same answer as last time changes nothing)
    property string pictured: ""            // (the pictures there were)
    readonly property var screens: m.page ? m.page.screens : []
    readonly property var targets: m.target === "all" ? m.screens : m.screens.filter(s => s.name === m.target)
    // the screen looked at: the one being changed ("all": the page's own)
    function here() { const n = m.target === "all" ? m.screenName : m.target; return m.screens.find(s => s.name === n) || m.screens.find(s => s.name === m.screenName) || m.screens.find(s => s.main) || m.screens[0] || {} }
    // a small picture's address, "" while it's still being made (page.pending, less what the background job has made since: rice.py walls-index)
    WatchedJson { id: made; path: sh.home + "/.cache/rice/thumbs.json"; active: ((m.page && m.page.pending) || []).length > 0 }
    readonly property var waiting: { const done = new Set((made.value && made.value.made) || []); return new Set(((m.page && m.page.pending) || []).filter(t => !done.has(t))) }
    function pic(thumb) { return thumb && !m.waiting.has(thumb) ? "file://" + thumb : "" }
    // how many graphics cards can tell their load (sysstats found them)
    readonly property int gpuCount: Shell.gpus && Shell.gpus.found && Shell.gpus.found.gpus ? Shell.gpus.found.gpus.filter(g => g.smi || (g.missing || []).indexOf("load") < 0).length : 0

    // ---- the queue ----
    property var now: null                  // { key, argv }: the one that runs
    property var queue: []
    property string status: ""              // what the last one said when it failed
    property double ranAt: 0                // when it began (seconds)
    function riceCmd(args) { return ["python3", sh.home + "/.config/plasma-rice/rice.py"].concat(args) }
    function run(key, argv) {
        if (Shell.dry) { console.warn("ATOM customize run", argv.slice(1).join(" ")); return }
        m.queue = m.queue.filter(q => q.key !== key).concat([{ key: key, argv: argv }])
        m.next()
    }
    function patch(obj) {
        if (!obj || !Object.keys(obj).length) return
        const json = JSON.stringify(obj)
        Shell.act("settings", json, () => m.run("patch" + ++m.turns, m.riceCmd(["settings", "patch", json])))
    }
    function next() {
        if (m.now || !m.queue.length) return
        m.now = m.queue[0]
        m.queue = m.queue.slice(1)
        m.ranAt = Date.now() / 1000
        m.status = ""
        sh.exec("tapply", m.now.argv)
    }
    function reload() { sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" page #tpage') }
    // what takes a moment longer (`rice.py page more`): { pointers: [{ id, name, pictures }], kde: its global themes, monos: the fonts whose letters
    // are all as wide, greets: { login, start, can } }
    property var more: ({})
    function reloadMore() { sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" page more #tmore') }
    RiceShell {
        id: sh
        onNewData: (source, data) => {
            const out = String(data["stdout"] ?? "").trim()
            if (source.indexOf("#tpage") >= 0) m.read(out)
            else if (source.indexOf("#tmore") >= 0) { try { m.more = JSON.parse(out) } catch (e) { console.warn("Atom customize: `atom page more` didn't answer:", e) } }
            else if (source.indexOf("#tapply") >= 0) m.done(data["exit code"] ?? 0, out, String(data["stderr"] ?? "").trim())
            disconnectSource(source)
        }
    }
    function read(out) {
        if (!out || out === m.told) return
        try { m.page = JSON.parse(out) } catch (e) { console.warn("Atom customize: `atom page` didn't answer:", e); return }
        m.told = out
        // the small pictures, and what's read in each (its name and its colours): made beside the page, only what's new (atom/wallindex.py)
        const pictures = JSON.stringify([m.page.walls.map(w => w.name), m.page.pending])
        if (pictures !== m.pictured) { m.pictured = pictures; sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" walls-index #windex') }
        // (the screen being changed was unplugged)
        if (m.target !== "all" && m.screens.length && !m.screens.some(s => s.name === m.target)) m.target = m.here().name
    }
    function done(code, out, err) {
        const key = m.now ? m.now.key : "", last = s => s.split("\n").pop(), ran = m.ranAt
        m.now = null
        if (code !== 0) { m.status = last(err) || last(out) || "Couldn't save that change."; m.failed(m.status) }
        else if (key.startsWith("undo") || key.startsWith("redo")) m.turned(last(out), key.startsWith("undo"))
        else { m.doneAt = ran; if (!m.sayChanged()) tell.restart() }
        if (m.queue.length) m.next(); else m.reload()
    }

    // ---- the way back ----
    WatchedJson { id: undoFile; path: sh.home + "/.local/state/rice/undo.json" }
    readonly property var back: undoFile.value && undoFile.value.format === 4 ? undoFile.value : ({})      // (atom/undo.py FORMAT; one of before can't be gone back to)
    readonly property var steps: m.back.steps || []
    readonly property var redos: m.back.redo || []
    property double openedAt: 0                 // when the page was opened (seconds)
    readonly property var since: m.steps.filter(s => s.at >= m.openedAt)         // what was changed on it
    function asOpened() { if (m.since.length) m.undo(m.since[0].id) }
    // (each press is a step of its own: none replaces the one that waits)
    property int turns: 0
    function undo(id) { if (m.steps.length) m.run("undo" + ++m.turns, m.riceCmd(id ? ["undo", String(id)] : ["undo"])) }
    function redo() { if (m.redos.length) m.run("redo" + ++m.turns, m.riceCmd(["redo"])) }
    // (the file's watch answers a moment after the command that wrote it)
    property double doneAt: 0
    function sayChanged() {
        const s = m.steps[m.steps.length - 1]
        if (!s || !(s.last >= m.doneAt - 0.5)) return false
        m.doneAt = 0
        tell.stop()
        m.changed(s.did)
        return true
    }
    onStepsChanged: if (m.doneAt > 0) m.sayChanged()
    Timer { id: tell; interval: 200; onTriggered: if (m.doneAt > 0) { m.sayChanged(); m.doneAt = 0 } }

    // ---- the taskbar of the screen looked at (page.bar, atom/bar.py page(): { screens: { name: { bar, bars, widgets, style, options } }, more }) ----
    readonly property var barInfo: m.page && m.page.bar ? m.page.bar : ({ screens: {} })
    property int barPicked: 0               // a second one on that screen, by its id, while it's the one looked at (0: the screen's own)
    onTargetChanged: m.barPicked = 0
    readonly property var barSecond: (m.barInfo.more || {})[m.barPicked] || null
    readonly property var barNow: m.barSecond || (m.barInfo.screens || {})[m.here().name] || (m.target === "all" ? Object.values(m.barInfo.screens || {})[0] : null) || null
    // which taskbar a command is about
    function barArgs() { return m.barSecond ? ["--bar", String(m.barPicked)] : m.target === "all" ? ["--bar", "all"] : ["--screen", m.target] }

    // ---- mixes (a material with what was chosen of it: Prefs.mixes) ----
    readonly property var materialNames: { const o = {}; for (const t of Prefs.materialList) o[t.key] = t.name; return o }
    function saveMix(name, area) { const n = String(name || "").trim(); if (n) m.run("mix", m.riceCmd(["material", "mix", "--screen", m.here().name, "save", n, area])) }
    function removeMix(id) { m.run("mix", m.riceCmd(["material", "mix", "remove", id])) }
    function suggestMix(mat) {
        const base = m.materialNames[mat] || "Mix", used = Prefs.mixes.map(x => x.name.toLowerCase())
        let i = 1
        while (used.indexOf((base + " " + i).toLowerCase()) >= 0) i++
        return base + " " + i
    }

    // ---- the looks that come with Atom ([{ id, name, desc, bar: { style, options }, set: { setting: value } }]: atom/presets.py READY) ----
    readonly property var ready: (m.page && m.page.ready) || []
    readonly property var surfaces: ["taskbar", "launcher", "panels", "windows", "keyboard"]
    // the desktop as it is, as a look (what keeping it would hold, as far as its card shows it), and with one of those on the screens being changed
    readonly property var worn: m.screens.map(s => {
        const set = {}, own = s.overrides || {}
        for (const p of m.surfaces) set[p + ".material"] = Prefs.get(p + ".material", s.id)
        for (const k of ["mood", "primary", "secondary", "tertiary"]) if (own[k]) set["colours." + k] = own[k]
        return Object.assign({}, s, { set: set, bar: (m.barInfo.screens || {})[s.name] })
    })
    // (`small`: only the screen looked at, for a card: it's the same on the others, and four of them in one tell nothing apart)
    function readyLook(r, small) { return { layout: m.worn.filter(e => !small || e.name === m.here().name).map(e => m.target === "all" || m.target === e.name ? Object.assign({}, e, { set: Object.assign({}, e.set, r.set), bar: r.bar }) : e) } }
    function barOption(styleId, opts, k) {
        if (opts && opts[k] !== undefined) return opts[k]
        const st = Things.all("style").find(s => s.key === styleId)
        const o = ((st && st.options) || []).find(x => x.id === k)
        return o ? o.default : undefined
    }
    function wearsReady(r) {
        const on = m.worn.filter(e => m.target === "all" || m.target === e.name)
        return on.length > 0 && on.every(e => {
            if (!m.surfaces.every(p => e.set[p + ".material"] === r.set[p + ".material"])) return false
            if (!e.bar) return true
            if (e.bar.style !== r.bar.style) return false
            const st = Things.all("style").find(s => s.key === e.bar.style)
            const keys = ((st && st.options) || []).map(o => o.id).concat(Object.keys((r.bar && r.bar.options) || {}))
            return keys.every(k => m.barOption(e.bar.style, e.bar.options, k) === m.barOption(r.bar.style, r.bar.options, k))
        })
    }
    function wearReady(r) { m.run("ready", m.riceCmd(["look", "wear", r.id, "--screen", m.target])) }
}
