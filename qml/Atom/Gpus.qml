import QtQuick

// The machine's GPUs, read for the system rings. atom/gpus.py finds them (`bin/gpus.py find`, run once by the
// widget) and says which files each one can be read from; this reads those every tick with XMLHttpRequest (no
// process): each GPU's runtime-PM status first, and nothing else of one that sleeps (reading it would wake it).
// NVIDIA GPUs are asked through nvidia-smi (the widget runs it: `smi`) only while awake, and an awake one that
// idles at most every `idleGap` s, so these reads never keep it from falling asleep. The rules are atom/gpus.py's
// (its docstring); tests/test_gpus.py runs this against the same fake machines as the Python.
//
//   Gpus { id: gpus; found: <find's JSON>; memo: {}; running: shown; interval: 2500; eager: popupOpen
//          onSmi: argv => run it, then gpus.takeSmi(stdout)
//          onLost: find them again }                (a file vanished: a driver reload, a GPU unplugged)
//   memo           what was read of each GPU, by id (nothing binds to it: `list` is what's handed out). Give
//                  every bar's reader the same object with the same `found` (Shell.gpus), a fresh one with a new
//                  `found`: a reader taking over picks up where the last one stopped, so moving the islands between
//                  screens doesn't cut an idle NVIDIA's quiet gap short
//   gpus.list      one entry per GPU: {id, name, short, vendor, integrated, asleep, estimate, missing,
//                  load (% | null), mem, memTotal (bytes | null), temp (C | null), power (W | null)}
//   gpus.busiest   the awake GPU doing the most work, gpus.load its load: the bar's one GPU ring
//   gpus.readable  some GPU can tell its load (else the bar has no GPU ring)
Item {
    id: gpus
    visible: false

    required property var found         // bin/gpus.py find's answer (null until it has come)
    required property var memo
    property bool running: false
    property int interval: 2500
    property bool eager: false

    signal smi(var argv)
    signal lost()

    readonly property bool ready: gpus.found !== null
    readonly property var gpuList: gpus.found ? gpus.found.gpus : []
    readonly property bool readable: gpus.gpuList.some(g => g.smi || g.missing.indexOf("load") < 0)
    property var list: []
    readonly property var busiest: {
        let best = null
        for (const e of gpus.list)
            if (!e.asleep && e.load !== null && (!best || e.load > best.load)) best = e
        return best
    }
    readonly property real load: gpus.busiest ? gpus.busiest.load : 0

    property int round: 0
    property bool smiPending: false
    property var smiAsked: []
    property real smiAt: 0
    property real lostAt: 0
    readonly property var statics: ["memTotal", "freqMin", "freqMax"]     // read once per discovery

    onFoundChanged: { gpus.smiPending = false; gpus.list = []; if (gpus.running) gpus.tick() }
    onEagerChanged: if (gpus.eager && gpus.running) gpus.tick()

    Timer {
        interval: gpus.interval
        running: gpus.running && gpus.gpuList.length > 0
        repeat: true
        triggeredOnStart: true
        onTriggered: gpus.tick()
    }

    function stateOf(id) {
        if (!gpus.memo[id])
            gpus.memo[id] = { asleep: false, woke: false, raw: {}, fixed: {}, loads: [], top: 0, lastSmi: 0,
                                busy: false, smi: {}, energy: null }
        return gpus.memo[id]
    }

    function read(path, done) {
        const x = new XMLHttpRequest()
        x.onreadystatechange = () => {
            if (x.readyState === XMLHttpRequest.DONE) done(x.status === 200 ? x.responseText : null)
        }
        x.open("GET", "file://" + path)
        x.send()
    }
    function num(text) {
        const v = parseFloat(text)
        return isFinite(v) ? v : null
    }
    function lose() {
        const now = Date.now()
        if (now - gpus.lostAt < 60000) return
        gpus.lostAt = now
        gpus.lost()
    }

    // one tick: every GPU's status, then the files of the awake ones; when all have answered, publish and ask
    // nvidia-smi about the awake NVIDIA GPUs that are due
    function tick() {
        const gs = gpus.gpuList
        if (!gs.length) return
        const r = ++gpus.round
        let pending = gs.length
        const done = () => { if (--pending === 0 && r === gpus.round) gpus.finish() }
        for (const g of gs) {
            gpus.read(g.status, text => {
                const st = gpus.stateOf(g.id)
                if (text === null) gpus.lose()
                const asleep = text !== null && (text.trim() === "suspended" || text.trim() === "suspending")
                if (st.asleep && !asleep) st.woke = true
                st.asleep = asleep
                if (asleep || g.smi) { done(); return }
                gpus.readFiles(g, st, done)
            })
        }
    }

    // a GPU's own files (a list of paths is summed), the static ones only once
    function readFiles(g, st, done) {
        const keys = Object.keys(g.files).filter(k => gpus.statics.indexOf(k) < 0 || !(k in st.fixed))
        let pending = keys.length
        if (!pending) { done(); return }
        for (const k of keys) {
            const paths = Array.isArray(g.files[k]) ? g.files[k] : [g.files[k]]
            let left = paths.length, sum = 0, bad = false
            for (const p of paths) {
                gpus.read(p, text => {
                    if (text === null) gpus.lose()
                    const v = text === null ? null : gpus.num(text)
                    if (v === null) bad = true; else sum += v
                    if (--left > 0) return
                    if (gpus.statics.indexOf(k) >= 0) { if (!bad) st.fixed[k] = sum }
                    else st.raw[k] = bad ? null : sum
                    if (--pending === 0) done()
                })
            }
        }
    }

    function finish() {
        const now = Date.now()
        for (const g of gpus.gpuList) {
            const st = gpus.stateOf(g.id)
            if (st.asleep || g.smi) continue
            const raw = st.raw, fixed = st.fixed
            let load = null
            if (g.estimate) load = gpus.intelLoad(raw.freq ?? null, fixed.freqMin ?? null, fixed.freqMax ?? null)
            else if (raw.load !== undefined && raw.load !== null) {
                // the median of the last three: an APU throws single 100 % readings as it wakes from GFXOFF
                st.loads = st.loads.concat([raw.load]).slice(-3)
                load = st.loads.slice().sort((a, b) => a - b)[(st.loads.length - 1) >> 1]
            }
            let power = raw.power != null ? raw.power / 1e6 : null
            if (power === null && raw.energy != null) {
                if (st.energy && now > st.energy.t) power = Math.max(0, (raw.energy - st.energy.v) / 1e6 / ((now - st.energy.t) / 1000))
                st.energy = { v: raw.energy, t: now }
            }
            st.values = { load: load, mem: raw.mem ?? null, memTotal: fixed.memTotal ?? null,
                          temp: raw.temp != null ? raw.temp / 1000 : null, power: power }
        }
        gpus.publish()
        gpus.askSmi(now)
    }

    function askSmi(now) {
        const ask = gpus.found ? gpus.found.smi : null
        if (!ask) return
        if (gpus.smiPending && now - gpus.smiAt < 15000) return
        const gap = (gpus.found.idleGap || 20) * 1000
        const due = gpus.gpuList.filter(g => {
            if (!g.smi) return false
            const st = gpus.stateOf(g.id)
            if (st.asleep) return false
            // an idle one gets a quiet gap after each read, so it can fall asleep (it's then left alone)
            return gpus.eager || st.woke || !st.lastSmi || now - st.lastSmi >= (st.busy ? gpus.interval : gap) - 250
        }).map(g => g.id)
        if (!due.length) return
        gpus.smiPending = true
        gpus.smiAt = now
        gpus.smiAsked = due
        gpus.smi(ask.cmd.concat(["-i", due.join(",")]))
    }

    // nvidia-smi's CSV for the GPUs asked (memory MiB, temperature C, power W, clocks MHz)
    function takeSmi(text) {
        const now = Date.now()
        const ask = gpus.found ? gpus.found.smi : null
        gpus.smiPending = false
        if (!ask) return
        const rows = {}
        for (const line of String(text || "").split("\n")) {
            const cells = line.split(",").map(c => c.trim())
            if (cells.length !== ask.fields.length) continue
            const row = {}
            ask.fields.forEach((f, i) => row[f] = f === "id" || f === "name" ? cells[i] : gpus.num(cells[i]))
            rows[gpus.pciId(row.id)] = row
        }
        for (const id of gpus.smiAsked) {
            const st = gpus.stateOf(id)
            st.lastSmi = now
            st.woke = false
            const row = rows[id]
            if (!row || st.asleep) continue
            const top = Math.max(st.top, (row.clockMax || 0) * (gpus.found.topStart || 0.6), row.clock || 0)
            st.top = top
            const load = row.load === null ? null : row.clock ? row.load * Math.min(1, row.clock / top) : row.load
            st.busy = load !== null && load >= (gpus.found.busy || 10)
            st.values = { load: load, mem: row.mem !== null ? row.mem * 1048576 : null,
                          memTotal: row.memTotal !== null ? row.memTotal * 1048576 : null,
                          temp: row.temp, power: row.power }
        }
        gpus.publish()
    }

    function publish() {
        gpus.list = gpus.gpuList.map(g => {
            const st = gpus.stateOf(g.id)
            const v = st.asleep ? {} : (st.values || {})
            return { id: g.id, name: g.name, short: g.short, vendor: g.vendor, integrated: g.integrated,
                     estimate: g.estimate, missing: g.missing, asleep: st.asleep,
                     load: v.load ?? null, mem: v.mem ?? null, memTotal: v.memTotal ?? null,
                     temp: v.temp ?? null, power: v.power ?? null }
        })
    }

    function intelLoad(freq, lo, hi) {
        if (freq === null) return null
        if (!freq || !hi) return 0
        return Math.max(0, Math.min(100, (freq - (lo || 0)) / Math.max(1, hi - (lo || 0)) * 100))
    }
    // nvidia-smi's "00000000:01:00.0" -> sysfs's "0000:01:00.0"
    function pciId(s) {
        const m = /^([0-9a-f]+):([0-9a-f]{2}):([0-9a-f]{2})\.([0-7])$/.exec(String(s).trim().toLowerCase())
        return m ? ("0000" + parseInt(m[1], 16).toString(16)).slice(-4) + ":" + m[2] + ":" + m[3] + "." + m[4] : String(s)
    }

    // ---------- words for the popup and the tooltip
    function gb(b) { return (b / 1073741824).toFixed(1) }
    // "2.0 / 8.0 GB", or "51 MB / 7.9 GB" below a gigabyte (an idle GPU's few MB would read 0.0)
    function memText(used, total) {
        const u = used < 1073741824 ? Math.round(used / 1048576) + " MB" : gpus.gb(used)
        return total ? u + " / " + gpus.gb(total) + " GB" : (used < 1073741824 ? u : u + " GB")
    }
    function loadText(e) { return e.asleep ? "asleep" : e.load === null ? "–" : Math.round(e.load) + "%" }
    function details(e) {
        const parts = [e.integrated ? "integrated" : "discrete"]
        if (e.asleep) return parts.concat(["asleep, not woken to read it"]).join("  ·  ")
        if (e.mem !== null)
            parts.push((e.integrated ? "memory " : "VRAM ") + gpus.memText(e.mem, e.memTotal))
        if (e.temp !== null) parts.push(Math.round(e.temp) + "°C")
        if (e.power !== null) parts.push(e.power.toFixed(e.power < 10 ? 1 : 0) + " W")
        if (e.estimate) parts.push("load from its clock")
        const m = e.missing
        if (m.length) parts.push("no " + (m.length > 1 ? m.slice(0, -1).join(", ") + " or " + m[m.length - 1] : m[0]) + " reading")
        return parts.join("  ·  ")
    }
    // the tooltip's part: "GPU 37%" for one, each by name for several ("RTX 4060 asleep  ·  Radeon 680M 3%")
    function summary() {
        if (gpus.list.length === 1) return "GPU " + gpus.loadText(gpus.list[0])
        return gpus.list.map(e => e.short + " " + gpus.loadText(e)).join("  ·  ")
    }
}
