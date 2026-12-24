import QtQuick
import Atom
import Rice

// How the desktop looks, as data, and the commands that change it: what the look deck (LookWindow.qml) and the launcher's Theme page
// (its ThemeModel is one of these, with the rest of that page) both need. What there is comes from `rice.py page`; every change is
// one of rice.py's commands. They queue: one runs at a time, and of a "live:" key only the latest waits behind it. `draft` has what's
// on its way, so it shows at once; `fresh()` says something changed that a list made from this must follow. Under the nested tests
// (Shell.debug) nothing is run: "ATOM theme run <args>" says what would have been.
// `target` is the screen being changed, or "all".
// The way back: every command keeps the desk as it was first (atom/undo.py; nothing to ask for here). `steps` are the last
// few, oldest first ({ id, what, did, at, desk }), read live from their file; `changed(did)` says one was made, undo(id) and
// redo() run, `turned(words, back)` says what they came to.
Item {
    id: lm
    visible: false
    required property string screenName     // the screen it's on: the one changed unless "all"
    property var page: null                 // rice.py page
    property string target: screenName      // an output name, or "all"
    signal fresh()
    signal reloading()                      // (the page is asked for again)
    property var keptDrafts: []             // the drafts a fresh page doesn't answer
    property string materialPlace: "taskbar"    // the place whose material is being chosen
    property bool materialInner: false          // its other half: the taskbar docked, the keyboard's keys
    // [{ id, name, inner: its other half's area }]: what a screen's surfaces are, each with a material of its own
    readonly property var places: [
        { id: "taskbar", name: "Taskbar", what: "the taskbar", inner: "taskbar_docked" },
        { id: "launcher", name: "Launcher", what: "the launcher and the power page" },
        { id: "sheets", name: "Panels", what: "the panels that open from the taskbar" },
        { id: "windows", name: "Windows", what: "apps, notifications, the game menu and Atom Settings" },
        { id: "keyboard", name: "Keyboard", what: "the on-screen keyboard", inner: "keys" },
    ]
    readonly property var place: places.find(p => p.id === materialPlace) || places[0]
    readonly property string materialArea: materialInner && place.inner ? place.inner : place.id
    property string busy: ""                // the key of what's being applied ("" = nothing)
    property string status: ""              // what the last command said when it failed
    property string pageRaw: ""
    property bool unread: false             // rice.py page didn't answer
    property var liveQueue: ({})            // per-key waiting live edits: key -> { key, argv, opts }
    readonly property bool hasLive: Object.keys(liveQueue).length > 0
    signal changed(string did)
    signal turned(string words, bool back)
    property double ranAt: 0                // when the last command began (seconds)
    WatchedJson { id: undoFile; path: sh.home + "/.local/state/rice/undo.json" }
    readonly property var steps: (undoFile.value && undoFile.value.steps) || []
    readonly property var redos: (undoFile.value && undoFile.value.redo) || []
    function undo(id) { if (steps.length) { draft = ({}); run("live:undo", riceCmd(id ? ["undo", String(id)] : ["undo"])) } }
    function redo() { if (redos.length) { draft = ({}); run("live:redo", riceCmd(["redo"])) } }
    // (the file's watch answers a moment after the command that wrote it)
    Timer {
        id: tellTimer
        interval: 150
        onTriggered: { const s = lm.steps[lm.steps.length - 1]; if (s && s.last >= lm.ranAt - 0.2) lm.changed(s.did) }
    }
    property var activeDraftKeys: []
    property bool activeNoReload: false
    property var draft: ({})                // values shown while they're on their way: { "accent:primary": "#hex", intensity, "kb:<id>:<key>" }
    readonly property real topSizeValue: draft["slider:top"] !== undefined ? Number(draft["slider:top"]) : ((page && page.top && page.top.size) ? Number(page.top.size) : 1.05)
    // the screen whose own taskbar size can be set: the one being edited (every screen: none)
    readonly property var uiScreen: target === "all" ? null : ((page && page.ui && page.ui.screens) || []).find(s => s.name === target) || null
    readonly property real tsizeValue: {
        const ui = (page && page.ui) || {}
        const ownRaw = draft["ui:own"] !== undefined ? draft["ui:own"] : (uiScreen ? uiScreen.own : null)
        const ownOn = ownRaw !== null && ownRaw !== undefined && Number(ownRaw) > 0
        return draft["slider:tsize"] !== undefined ? Number(draft["slider:tsize"]) : (ownOn ? Number(ownRaw) : (ui.size || 1))
    }

    // the size on each screen's normal size, or the same everywhere; and a size of the edited screen's own, or the shared one
    readonly property bool autoSize: draft["ui:auto"] ?? !!((page && page.ui) || {}).auto
    function setAutoSize(on) { setDraft("ui:auto", on); run("live:uiauto", riceCmd(["ui", "set", "--auto", String(on)]), { draftKeys: ["ui:auto"] }) }
    readonly property bool ownSize: { const o = draft["ui:own"] !== undefined ? draft["ui:own"] : uiScreen ? uiScreen.own : null; return Number(o) > 0 }
    function setOwnSize(on) {
        const sc = uiScreen
        if (!sc) return
        const v = on ? Math.round(Number(sc.size || 1) * 100) / 100 : null, d = Object.assign({}, draft, { "ui:own": v })
        delete d["slider:tsize"]
        draft = d
        fresh()
        run("live:uiown", riceCmd(["ui", "set", "--screen", sc.name, "--own", on ? String(v) : "auto"]), { draftKeys: ["ui:own"] })
    }

    // the small pictures still on their way (page.pending, less what the page's background job has made since: rice.py
    // walls-index). pic(thumb) is a picture's address, "" while it isn't there: its card fills in when it is
    WatchedJson { id: madeFile; path: sh.home + "/.cache/rice/thumbs.json"; active: ((lm.page && lm.page.pending) || []).length > 0 }
    readonly property var waiting: {
        const p = (page && page.pending) || [], made = new Set(p.length && madeFile.value ? madeFile.value.made || [] : [])
        return new Set(p.filter(t => !made.has(t)))
    }
    function pic(thumb) { return thumb && !waiting.has(thumb) ? "file://" + thumb : "" }

    readonly property var screens: page ? page.screens : []
    readonly property var targets: target === "all" ? screens : screens.filter(s => s.name === target)
    readonly property string targetLabel: target === "all" ? "every screen" : "the " + ((screens.find(s => s.name === target) || {}).label || target)

    RiceShell {
        id: sh
        onNewData: (source, data) => {
            const out = data["stdout"] ?? ""
            const kind = (source.match(/#(\w+)(?: \d+)?$/) || [])[1]
            // the same answer as last time changes nothing (the stage asks on every opening)
            if (kind === "tpage") {
                lm.unread = !out && !lm.page
                if (out && out !== lm.pageRaw) {
                    try {
                        lm.page = JSON.parse(out)
                        lm.pageRaw = out
                        // (a material on its way is in the page now)
                        if (lm.draft.material !== undefined && !/^live:(material|mix)$/.test(lm.busy) && !lm.hasLive) {
                            const d = Object.assign({}, lm.draft); delete d.material; lm.draft = d
                        }
                        const scrs = (lm.page && lm.page.screens) || []
                        if (lm.target !== "all" && scrs.length && !scrs.some(s => s.name === lm.target)) {
                            const fallback = scrs.find(s => s.name === lm.screenName) || scrs.find(s => s.main) || scrs[0]
                            if (fallback) lm.target = fallback.name
                        }
                        lm.fresh()
                    } catch (e) { }
                }
            }
            else if (kind === "tapply") {
                const code = data["exit code"] ?? 0
                const failedKeys = lm.activeDraftKeys
                const skipReload = lm.activeNoReload
                lm.activeDraftKeys = []
                lm.activeNoReload = false
                lm.status = code !== 0 ? String(data["stderr"] ?? "").trim().split("\n").pop() : ""
                if (code !== 0 && failedKeys.length) {
                    const d = Object.assign({}, lm.draft)
                    for (const dk of failedKeys) delete d[dk]
                    lm.draft = d
                    lm.fresh()
                }
                const back = lm.busy === "live:undo"
                if (back || lm.busy === "live:redo") { if (code === 0) lm.turned(String(data["stdout"] ?? "").trim().split("\n").pop(), back) }
                else if (code === 0) tellTimer.restart()
                lm.busy = ""
                const nextKeys = Object.keys(lm.liveQueue)
                if (nextKeys.length) {
                    const nk = nextKeys[0]
                    const next = lm.liveQueue[nk]
                    const q = Object.assign({}, lm.liveQueue)
                    delete q[nk]
                    lm.liveQueue = q
                    lm.run(next.key, next.argv, next.opts)
                } else if (!skipReload) {
                    lm.reload()
                }
            }
            disconnectSource(source)
        }
    }
    function reload() {
        sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" page #tpage')
        reloading()
    }
    function riceCmd(args) { return ["python3", sh.home + "/.config/plasma-rice/rice.py"].concat(args) }
    function run(key, argv, opts) {
        if (busy) {
            if (key.startsWith("live:")) {
                const q = Object.assign({}, liveQueue)
                q[key] = { key: key, argv: argv, opts: opts || null }
                liveQueue = q
            }
            return
        }
        if (Shell.debug) { console.warn("ATOM theme run", argv.slice(1).join(" ")); return }   // the nested tests: never for real
        busy = key
        ranAt = Date.now() / 1000
        activeDraftKeys = (opts && opts.draftKeys) || []
        activeNoReload = !!(opts && opts.noReload)
        status = ""
        sh.exec("tapply", argv)
    }
    function setDraft(k, v, rebuild) {
        const d = Object.assign({}, draft)
        d[k] = v
        draft = d
        if (rebuild !== false) fresh()
    }
    function dropDraft(k, v) { if (draft[k] !== undefined && Math.abs(draft[k] - v) < 0.001) { const d = Object.assign({}, draft); delete d[k]; draft = d } }
    // a size slider let go at v (on its steps): shown at once, applied in the background (the latest per key waits)
    function slide(it, v) {
        if (!it || !it.slider) return
        v = Math.round(Math.round(Math.max(it.min, Math.min(it.max, v)) / it.step) * it.step * 100) / 100
        const dk = "slider:" + it.key
        // (no fresh(): the sliders follow lsizeValue, topSizeValue and tsizeValue, and the cards stay as they are)
        setDraft(dk, v, false)
        const argv = it.key === "lsize" ? ["launcher", "size", String(v)]
                   : it.key === "top" ? ["top", "size", String(v)]
                   : it.own ? ["ui", "set", "--screen", it.screen || screenName, "--own", String(v)]
                   : ["ui", "set", "--size", String(v)]
        run("live:" + it.key, riceCmd(argv), { draftKeys: [dk], noReload: it.key === "lsize" })
    }
    function sizeText(v) { return Number(v).toFixed(2) + "×" }
    // the strip at the top of every screen (atom/strip.py: every taskbar shares ~/.local/state/rice/glimpse.json, live)
    WatchedJson { id: stripFile; path: sh.home + "/.local/state/rice/glimpse.json" }
    readonly property var strip: Object.assign({ showStrip: true, glimpseStyle: "pills", stripHeight: 8, showNames: false, thumbnails: true, showMedia: true,
                                                 order: "alpha", dwellDelay: 700 }, stripFile.value || {}, draft.strip || {})
    // `change`: { its key in the file: value }; `words`: the same for the command (["look=line"])
    function setStrip(change, words) {
        setDraft("strip", Object.assign({}, draft.strip || {}, change), false)
        run("live:strip:" + words.map(w => w.split("=")[0]).join(), riceCmd(["top", "strip"].concat(words)), { draftKeys: ["strip"], noReload: true })
    }
    Connections {
        target: stripFile
        function onChanged() {
            const d = lm.draft.strip, v = stripFile.value || {}
            if (d && Object.keys(d).every(k => d[k] === v[k])) { const n = Object.assign({}, lm.draft); delete n.strip; lm.draft = n }
        }
    }
    // the taskbar's GPU rings (settings bar.gpus, read live by sysstats through Prefs.barGpus): offered on machines
    // with two or more GPUs that can tell their load (Shell.gpus: what sysstats found)
    readonly property int gpuCount: Shell.gpus && Shell.gpus.found && Shell.gpus.found.gpus
        ? Shell.gpus.found.gpus.filter(g => g.smi || (g.missing || []).indexOf("load") < 0).length : 0
    readonly property var gpuRings: [
        { mode: "busiest", name: "The busiest", icon: "stadia_controller",
          desc: "One GPU ring on the taskbar, for whichever GPU is working hardest; the popup lists them all." },
        { mode: "each", name: "One per GPU", icon: "view_week",
          desc: "A ring for each GPU on the taskbar, a sleeping one's empty and dimmed." },
    ]
    readonly property string gpuRingsValue: draft.gpus !== undefined ? draft.gpus : Prefs.barGpus
    function setGpuRings(mode) {
        if (gpuRingsValue === mode) return
        setDraft("gpus", mode, false)
        run("live:gpus", riceCmd(["bar", "gpus", mode]), { draftKeys: ["gpus"], noReload: true })
    }
    // The taskbars (page.bar, atom/bar.py page(): { styles, screens: { name: { bar, bars, widgets, style, options } },
    // newScreens, follow }): the style and its options go to the screens edited; what's on the bars is arranged on
    // them, in Atom's taskbar editor.
    readonly property var barInfo: page && page.bar ? page.bar : ({ styles: [], screens: {}, newScreens: true, follow: true })
    readonly property var barStyles: barInfo.styles || []
    readonly property int barCount: Object.keys(barInfo.screens || {}).length
    // the bar shown: the screen's being edited (every screen: the launcher's own, then any)
    readonly property string barScreen: {
        const have = barInfo.screens || {}
        for (const n of [target === "all" ? screenName : target, target === "all" ? (Object.keys(have)[0] || "") : ""]) if (have[n]) return n
        return ""
    }
    readonly property var barNow: {
        const b = (barInfo.screens || {})[barScreen]
        if (!b) return null
        const d = draft.bar
        if (!d || (d.target !== "all" && d.target !== barScreen)) return b
        return Object.assign({}, b, d.style ? { style: d.style } : {}, { options: Object.assign({}, b.options || {}, d.options || {}) })
    }
    readonly property var barStyle: barNow ? barStyles.find(s => s.id === barNow.style) || null : null
    function barOption(o) { const v = ((barNow && barNow.options) || {})[o.key]; return v === undefined ? o.default : v }
    function barArgs() { return target === "all" ? ["--bar", "all"] : ["--screen", target] }
    function draftBar(change) {
        const d = draft.bar && draft.bar.target === target ? draft.bar : { target: target, options: {} }
        setDraft("bar", Object.assign({}, d, change), false)
    }
    function setBarStyle(id) {
        if (!barNow || barNow.style === id) return
        draftBar({ style: id })
        run("live:barstyle", riceCmd(["bar", "style"].concat(barArgs(), [id])), { draftKeys: ["bar"] })
    }
    function setBarOption(key, v) {
        if (!barNow || !barStyle) return
        const o = Object.assign({}, (draft.bar && draft.bar.target === target && draft.bar.options) || {}); o[key] = v
        draftBar({ options: o })
        run("live:baropt:" + key, riceCmd(["bar", "option"].concat(barArgs(), [key + "=" + v])), { draftKeys: ["bar"] })
    }
    readonly property bool barFollow: draft.follow !== undefined ? draft.follow : Prefs.barFollow
    function setBarFollow(on) { setDraft("follow", on, false); run("live:barfollow", riceCmd(["bar", "follow", on ? "on" : "off"]), { draftKeys: ["follow"], noReload: true }) }
    readonly property bool barNewScreens: draft.newScreens !== undefined ? draft.newScreens : barInfo.newScreens !== false
    function setBarNewScreens(on) { setDraft("newScreens", on, false); run("live:barnew", riceCmd(["bar", "new-screens", on ? "on" : "off"]), { draftKeys: ["newScreens"] }) }
    // this screen's bar on every other screen: its islands, its style and its settings (each keeps its size)
    function copyBar() { if (barScreen) run("live:barcopy", riceCmd(["bar", "copy", "--screen", barScreen])) }
    // the screen whose colours are shown: the one being edited (every screen: the launcher's own)
    function here() { const n = target === "all" ? screenName : target; return screens.find(s => s.name === n) || screens.find(s => s.name === screenName) || screens.find(s => s.main) || screens[0] || {} }
    function screenLabel(name) { const sc = screens.find(x => x.name === name || x.id === name); return sc ? sc.label : name }
    // every material there is, live from Atom Prefs (Atom's own, then yours as `atom material add` built them: one
    // added shows up at once), each { id, name, desc, kind, builtin, author, animated, params: [{ id, name, min,
    // max, step, default }] }. Liquid glass isn't a field material: its entry is here.
    readonly property var materialCatalog: Prefs.materials.map(id => {
        const i = Prefs.materialInfo(id)
        return i ? { id: id, name: i.name, desc: i.description || "", kind: i.kind, builtin: !!i.builtin, author: i.author || "",
                     animated: !!i.animated, params: i.params || [] }
                 : { id: id, name: "Liquid glass", desc: "Glass that bends what's behind it at its rim, windows included.",
                     kind: "live", builtin: true, author: "", animated: false, params: [] }
    })
    readonly property var materialNames: {
        const o = { noise: "Grain" }
        for (const m of materialCatalog) o[m.id] = m.name
        return o
    }
    // `style` on the places `parts` of the screens edited
    function wear(style, parts) {
        setDraft("material", { target: target, parts: parts, style: style })
        run("live:material", riceCmd(["material", "--screen", target, "--part", parts.join(","), style]), { draftKeys: ["material"] })
    }
    // a parameter let go at v: Atom Prefs reads it back from the settings (every surface and card wearing it
    // follows), KWin gets it with the windows' file
    function setMaterialParam(mid, pid, v) {
        run("live:mparam:" + mid + ":" + pid, riceCmd(["material", "set", mid, pid, String(v)]), { noReload: true })
    }
    // what a place (a part, "taskbar_docked" or "keys") adds to its material, on the screens edited: read back live
    // through Prefs.adds()
    function placeCmd(area, rest) { return riceCmd(["material", "modifier"].concat(target === "all" ? [] : ["--screen", target], [area], rest)) }
    function setPlace(area, key, v) { run("live:place:" + area + ":" + key, placeCmd(area, [key, String(v)]), { noReload: true }) }
    function resetPlace(area) { run("live:place:" + area + ":reset", placeCmd(area, ["reset"]), { noReload: true }) }
    // the mixes (Prefs.mixes: live, no reload needed but for what the screens wear)
    function wearMix(m, area) {
        setDraft("material", { target: target, parts: [area === "taskbar_docked" ? "taskbar" : area], style: m.material })
        run("live:material", riceCmd(["material", "mix"].concat(target === "all" ? [] : ["--screen", target], ["wear", m.id, area])), { draftKeys: ["material"] })
    }
    function saveMix(name, area) {
        const n = String(name || "").trim()
        if (n) run("live:mix", riceCmd(["material", "mix", "--screen", target === "all" ? screenName : target, "save", n, area]), { noReload: true })
    }
    function removeMix(id) { run("live:mix", riceCmd(["material", "mix", "remove", id]), { noReload: true }) }
    function suggestMix(mat) {
        const base = materialNames[mat] || "Mix", used = Prefs.mixes.map(m => m.name.toLowerCase())
        let i = 1
        while (used.indexOf((base + " " + i).toLowerCase()) >= 0) i++
        return base + " " + i
    }
    // what a screen wears, with a pick on its way shown already
    function wearing(s) {
        const m = Object.assign({}, (s && s.materials) || {})
        const d = draft.material
        if (d && s && (d.target === "all" || d.target === s.name)) for (const p of d.parts) m[p] = d.style
        return m
    }
    // the materials worn on the places `ps` of the screens edited, by name
    function materialsOn(ps) {
        const out = []
        for (const s of targets) for (const p of ps) { const n = materialNames[wearing(s)[p]]; if (n && out.indexOf(n) < 0) out.push(n) }
        return out
    }
    // the looks that come with Atom ([{ id, name, desc, bar: { style, options }, materials }]: atom/presets.py READY), and one of
    // them as a look for its card: this desk with the edited screens in it
    readonly property var ready: (page && page.ready) || []
    function readyLook(r) {
        return { layout: deskLook.layout.map(e => target === "all" || target === e.name ? Object.assign({}, e, { materials: r.materials, bar: r.bar }) : e) }
    }
    function wearsReady(r) {
        const same = s => {
            const m = wearing(s), b = (barInfo.screens || {})[s.name]
            return Object.keys(r.materials).every(p => m[p] === r.materials[p])
                && (!b || (b.style === r.bar.style && Object.keys(r.bar.options).every(k => (b.options || {})[k] === r.bar.options[k])))
        }
        return targets.length > 0 && targets.every(same)
    }
    function wearReady(r) { run("live:ready", riceCmd(["look", "wear", r.id, "--screen", target])) }
    // the part of look `p` that goes on screen `name`
    function lookOn(p, name) {
        const l = p.layout || [], pl = p.plan && p.plan[name]
        return l.find(e => pl && e.id === pl.from) || l.find(e => e.main) || l[0] || null
    }
    // this desk as a look: what saving it would keep, as far as its card shows it
    readonly property var deskLook: ({ layout: screens.map(s => Object.assign({}, s, { materials: wearing(s), bar: (barInfo.screens || {})[s.name] })) })
    // a fresh page replaces what was shown while on its way
    onPageRawChanged: if (!busy && !hasLive) {
        const d = {}
        for (const k of keptDrafts) if (draft[k] !== undefined) d[k] = draft[k]
        draft = d
    }
    onTargetChanged: fresh()
    Connections {
        target: Prefs
        function onBarFollowChanged() { if (lm.draft.follow === Prefs.barFollow) { const d = Object.assign({}, lm.draft); delete d.follow; lm.draft = d } }
        function onBarGpusChanged() { if (lm.draft.gpus === Prefs.barGpus) { const d = Object.assign({}, lm.draft); delete d.gpus; lm.draft = d } }
    }
}
