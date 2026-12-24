import QtQuick
import Atom
import Rice

// The Theme page's data and actions (look-free: ThemeStudio draws it, in every launcher style): what `rice.py page`
// says (the collection, the screens, the saved looks, the moods, the size settings) and `rgb.py status` (the
// keyboards), as rows of items by id (looks, walls, colours, materials, lsize, lstyle, selector, top, tsize, kb-<id>), and
// the commands that change them (rice.py <image> / preset load / theme set / ui set / desk backing, rgb.py set). The desk
// clock's backing is no row: `backings`, backingValue (Prefs.deskBacking, or the pick on its way) and setBacking(mode) (its
// date and the taskbar's GPU rings alike: dates/dateValue/setDate, gpuRings/gpuRingsValue/setGpuRings); nor is
// its depth effect: depthOn, depthInfo (page.depth), depthStatus (its job, bin/depth.py) and setDepth(on); nor the
// lock screen: lockInfo (page.lock), lockFaces, lockFace, setLockFace, lockDepth, setLockDepth, lockNow; nor the taskbars: barInfo (page.bar), barNow, barStyles, setBarStyle, setBarOption, copyBar, editBar, setBarFollow, setBarNewScreens. Applying re-themes
// the desktop, and the launcher with it: its palette follows. Under the nested tests (Shell.debug) nothing is run:
// "ATOM theme run <args>" says what would have been.
// The way back: every command keeps the desk as it was first (atom/undo.py; nothing to ask for here). `steps` are the last
// few, oldest first ({ id, what, did, at, desk }), read live from their file; `changed(did)` says one was made, undo(id) and
// redo() run, `turned(words, back)` says what they came to.
// Items: { kind: look | save | wall | colours-auto | mood | accent | material | selector | launcherstyle | kb | lsize |
// top | tsize, key, name, current, desc, ... }; the three sizes carry { slider: true, v, min, max, step, def } (slide(it, v)).
// `target` is the screen being edited (or "all"): wallpapers, colours and materials go to it, and the colours shown
// are its own. Materials (atom/materials.py) go on the place `materialPlace` says (one of `places`: each screen keeps its
// own apart), and so do its options (Prefs.adds; setPlace).
// Live edits (an accent's colour, the intensity, a slider, a keyboard's brightness) queue: one command runs at a time
// and only the latest value waits behind it.
Item {
    id: tm
    visible: false
    required property var launcher
    required property RicePalette rice
    required property string screenName     // the launcher's screen: the one edited unless "all"
    property var page: null                 // rice.py page
    property var lights: null               // rgb.py status
    property string target: screenName      // an output name, or "all"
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
    property var rows: []
    property int rev: 0
    property string pageRaw: ""
    property string lightsRaw: ""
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
        onTriggered: { const s = tm.steps[tm.steps.length - 1]; if (s && s.last >= tm.ranAt - 0.2) tm.changed(s.did) }
    }
    property var activeDraftKeys: []
    property bool activeNoReload: false
    property var draft: ({})                // values shown while they're on their way: { "accent:primary": "#hex", intensity, "kb:<id>:<key>" }
    // Dedicated reactive slider values so sliding never forces tm.build() to recreate GPU-shader card Repeaters
    readonly property real lsizeValue: draft["slider:lsize"] !== undefined ? Number(draft["slider:lsize"]) : launcher.homeSize
    readonly property real topSizeValue: draft["slider:top"] !== undefined ? Number(draft["slider:top"]) : ((page && page.top && page.top.size) ? Number(page.top.size) : 1.05)
    // the screen whose own taskbar size can be set: the one being edited (every screen: none)
    readonly property var uiScreen: target === "all" ? null : ((page && page.ui && page.ui.screens) || []).find(s => s.name === target) || null
    readonly property real tsizeValue: {
        const ui = (page && page.ui) || {}
        const ownRaw = draft["ui:own"] !== undefined ? draft["ui:own"] : (uiScreen ? uiScreen.own : null)
        const ownOn = ownRaw !== null && ownRaw !== undefined && Number(ownRaw) > 0
        return draft["slider:tsize"] !== undefined ? Number(draft["slider:tsize"]) : (ownOn ? Number(ownRaw) : (ui.size || 1))
    }

    // the small pictures still on their way (page.pending, less what the page's background job has made since: rice.py
    // walls-index). pic(thumb) is a picture's address, "" while it isn't there: its card fills in when it is
    WatchedJson { id: madeFile; path: sh.home + "/.cache/rice/thumbs.json"; active: ((tm.page && tm.page.pending) || []).length > 0 }
    readonly property var waiting: {
        const p = (page && page.pending) || [], made = new Set(p.length && madeFile.value ? madeFile.value.made || [] : [])
        return new Set(p.filter(t => !made.has(t)))
    }
    function pic(thumb) { return thumb && !waiting.has(thumb) ? "file://" + thumb : "" }

    readonly property var screens: page ? page.screens : []
    readonly property var modules: page && page.modules ? page.modules : []
    // the ones there is something of to see: their look is chosen here, everything else about a module in Atom Settings
    readonly property var lookModules: modules.filter(m => m.plasmoid || (m.schema || []).some(o => o.look))
    readonly property var missingBarModules: page && page.missingBarModules ? page.missingBarModules : []
    readonly property var targets: target === "all" ? screens : screens.filter(s => s.name === target)
    readonly property string targetLabel: target === "all" ? "every screen" : "the " + ((screens.find(s => s.name === target) || {}).label || target)

    RiceShell {
        id: sh
        onNewData: (source, data) => {
            const out = data["stdout"] ?? ""
            const kind = (source.match(/#(\w+)(?: \d+)?$/) || [])[1]
            // the same answer as last time changes nothing (the stage asks on every opening)
            if (kind === "tpage") {
                tm.unread = !out && !tm.page
                if (out && out !== tm.pageRaw) {
                    try {
                        tm.page = JSON.parse(out)
                        tm.pageRaw = out
                        // (a material on its way is in the page now)
                        if (tm.draft.material !== undefined && !/^(material|mix):/.test(tm.busy)) {
                            const d = Object.assign({}, tm.draft); delete d.material; tm.draft = d
                        }
                        const scrs = (tm.page && tm.page.screens) || []
                        if (tm.target !== "all" && scrs.length && !scrs.some(s => s.name === tm.target)) {
                            const fallback = scrs.find(s => s.name === tm.screenName) || scrs.find(s => s.main) || scrs[0]
                            if (fallback) tm.target = fallback.name
                        }
                        tm.build()
                    } catch (e) { }
                }
            }
            else if (kind === "ticons") { try { tm.iconThemes = JSON.parse(out).themes } catch (e) { tm.iconThemes = tm.iconThemes || [] } }
            else if (kind === "tlights") { if (out && out !== tm.lightsRaw) try { tm.lights = JSON.parse(out); tm.lightsRaw = out; tm.build() } catch (e) { } }
            else if (kind === "tapply") {
                const code = data["exit code"] ?? 0
                const failedKeys = tm.activeDraftKeys
                const skipReload = tm.activeNoReload
                tm.activeDraftKeys = []
                tm.activeNoReload = false
                tm.status = code !== 0 ? String(data["stderr"] ?? "").trim().split("\n").pop() : ""
                if (code !== 0 && failedKeys.length) {
                    const d = Object.assign({}, tm.draft)
                    for (const dk of failedKeys) delete d[dk]
                    tm.draft = d
                    tm.build()
                }
                const back = tm.busy === "live:undo"
                if (back || tm.busy === "live:redo") { if (code === 0) tm.turned(String(data["stdout"] ?? "").trim().split("\n").pop(), back) }
                else if (code === 0) tellTimer.restart()
                tm.busy = ""
                const nextKeys = Object.keys(tm.liveQueue)
                if (nextKeys.length) {
                    const nk = nextKeys[0]
                    const next = tm.liveQueue[nk]
                    const q = Object.assign({}, tm.liveQueue)
                    delete q[nk]
                    tm.liveQueue = q
                    tm.run(next.key, next.argv, next.opts)
                } else if (!skipReload) {
                    tm.reload()
                }
            }
            disconnectSource(source)
        }
    }
    function reload() {
        sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" page #tpage')
        sh.connectSource('python3 "$HOME/.config/plasma-rice/bin/rgb.py" status #tlights')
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
    // what Enter (or the bright pill) does to an item
    function apply(it) {
        if (!it || busy) return
        if (it.kind === "wall") run(it.key, riceCmd([it.path, "--screen", target]))
        else if (it.kind === "look") run(it.key, riceCmd(["preset", "load", it.name]))
        else if (it.kind === "colours-auto") run(it.key, riceCmd(["theme", "reset", "--screen", target]))
        else if (it.kind === "mood") run(it.key, riceCmd(["theme", "set", "--screen", target, "--mood", it.mood]))
        else if (it.slider) slide(it, it.v)
        else if (it.kind === "material") wear(it.style, [materialPlace])
        else if (it.kind === "selector") run(it.key, riceCmd(["selector", it.style]), { noReload: true })
        else if (it.kind === "kb") {
            const a = it.args
            const dks = []
            for (let i = 0; i + 1 < a.length; i += 2) {
                const dk = "kb:" + it.dev + ":" + a[i].slice(2)
                dks.push(dk)
                setDraft(dk, a[i + 1] === "true" ? true : a[i + 1] === "false" ? false : a[i + 1])
            }
            run(it.key, ["python3", sh.home + "/.config/plasma-rice/bin/rgb.py", "set", it.dev].concat(a), { draftKeys: dks })
        }
        else if (it.kind === "launcherstyle") { if (!it.current) { run(it.key, riceCmd(["launcher", "style", it.style]), { noReload: true }); launcher.restyle(it.style) } }
    }

    // ------------------------------------------------------------------ live edits and the rows' tools
    function setDraft(k, v, rebuild) {
        const d = Object.assign({}, draft)
        d[k] = v
        draft = d
        if (rebuild !== false) build()
    }
    function dropDraft(k, v) { if (draft[k] !== undefined && Math.abs(draft[k] - v) < 0.001) { const d = Object.assign({}, draft); delete d[k]; draft = d } }
    // a size slider let go at v (on its steps): shown at once, applied in the background (the latest per key waits)
    function slide(it, v) {
        if (!it || !it.slider) return
        v = Math.round(Math.round(Math.max(it.min, Math.min(it.max, v)) / it.step) * it.step * 100) / 100
        const dk = "slider:" + it.key
        // Do not call build() here: sliders bind to reactive lsizeValue/topSizeValue/tsizeValue so card Repeaters stay alive
        setDraft(dk, v, false)
        const argv = it.key === "lsize" ? ["launcher", "size", String(v)]
                   : it.key === "top" ? ["top", "size", String(v)]
                   : it.own ? ["ui", "set", "--screen", it.screen || screenName, "--own", String(v)]
                   : ["ui", "set", "--size", String(v)]
        run("live:" + it.key, riceCmd(argv), { draftKeys: [dk], noReload: it.key === "lsize" })
    }
    function sizeText(v) { return Number(v).toFixed(2) + "×" }
    // the desk clock's backing (settings desk.backing, read live by the desk through Prefs.deskBacking): a soft frost
    // behind the clock's text, never, where the spot under it is busy (layout.py measures it), or always
    readonly property var backings: [
        { mode: "off", name: "Off", icon: "block", desc: "The clock stands on the wallpaper alone, wherever it sits." },
        { mode: "auto", name: "When needed", icon: "auto_awesome",
          desc: "A soft frost fades in behind the clock only where the wallpaper under it is too busy or too bright to read on." },
        { mode: "always", name: "Always", icon: "blur_on", desc: "A soft frost behind the clock on every wallpaper." },
    ]
    readonly property string backingValue: draft.backing !== undefined ? draft.backing : Prefs.deskBacking
    function backingName(mode) { const b = backings.find(x => x.mode === mode); return b ? b.name : "" }
    function setBacking(mode) {
        if (backingValue === mode) return
        setDraft("backing", mode, false)
        run("live:backing", riceCmd(["desk", "backing", mode]), { draftKeys: ["backing"], noReload: true })
    }
    // the desk clock's date (settings desk.date, read live through Prefs.deskDate)
    readonly property var dates: [
        { mode: "auto", name: "Automatic", icon: "auto_awesome",
          desc: "The full date, and the short one on a portrait screen's stacked clock or wherever the full one doesn't fit." },
        { mode: "short", name: "Short", icon: "short_text", desc: "The short date on every clock: FRI · 18 DEC." },
        { mode: "long", name: "Full", icon: "notes", desc: "The full date wherever it fits, portrait screens too: FRIDAY · 18 DECEMBER." },
        { mode: "off", name: "Hidden", icon: "block", desc: "No date under the time." },
    ]
    readonly property string dateValue: draft.date !== undefined ? draft.date : Prefs.deskDate
    function dateName(mode) { const b = dates.find(x => x.mode === mode); return b ? b.name : "" }
    function setDate(mode) {
        if (dateValue === mode) return
        setDraft("date", mode, false)
        run("live:date", riceCmd(["desk", "date", mode]), { draftKeys: ["date"], noReload: true })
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
    // The taskbars (page.bar = rice.py bar: { styles, screens: { name: { bar, bars, widgets, style, options } },
    // newScreens, follow }): the style and its options go to the screens edited; what's on the bars is arranged on
    // them, in Atom's taskbar editor (editBar).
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
    // Atom's taskbar editor, on that bar: the launcher makes way
    function editBar() {
        if (!barScreen) return
        if (Shell.debug) { console.warn("ATOM theme run", ["bar", "edit", "--screen", barScreen].join(" ")); return }
        launcher.close(true)
        sh.exec("baredit", riceCmd(["bar", "edit", "--screen", barScreen]))
    }
    // the desk clock's depth effect (native module `depth`, atom/depth.py; off by default): page.depth = { on, modelMB,
    // runtimeMB, installed }; while it's on, its job's state ({ state: setup | working | ready | error | idle, step,
    // progress 0..1, done, total, message }) is watched, so the page shows the download as it goes
    readonly property var depthInfo: page && page.depth ? page.depth : null
    readonly property bool depthOn: draft.depth !== undefined ? draft.depth : Prefs.moduleEnabled("depth", false)
    WatchedJson { id: depthJob; path: sh.home + "/.cache/rice/depth/status.json"; active: tm.depthOn || tm.lockDepth }
    readonly property var depthStatus: depthOn || lockDepth ? depthJob.value : null
    function retryDepth() {         // (a failed setup, gone at once more: its status says how it goes)
        if (Shell.debug) { console.warn("ATOM theme depth retry"); return }
        sh.connectSource('setsid -f "$HOME/.config/plasma-rice/bin/depth.py" job >/dev/null 2>&1 #depth')
    }
    function setDepth(on) {
        if (depthOn === on) return
        setDraft("depth", on, false)
        run("live:depth", riceCmd(["modules", on ? "enable" : "disable", "depth"]), { draftKeys: ["depth"], noReload: true })
    }
    // the icons (rice.py icons, asked for by the section that shows them: null until it has answered) and the music on the desk
    property var iconThemes: null
    readonly property string iconTheme: draft.icons !== undefined ? draft.icons : page ? page.icons || "" : ""
    function loadIcons() { sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" icons --json #ticons') }
    function setIcons(id) {
        if (iconTheme === id) return
        setDraft("icons", id, false)
        run("live:icons", riceCmd(["icons", id]), { draftKeys: ["icons"] })
    }
    readonly property bool deskMusic: draft.music !== undefined ? draft.music : !page || page.music !== "off"
    function setDeskMusic(on) {
        setDraft("music", on, false)
        run("live:music", riceCmd(["desk", "music", on ? "on" : "off"]), { draftKeys: ["music"] })
    }
    // the lock screen (page.lock: atom/lock.py): Atom's face on it or "plasma", its own depth effect's switch, and what it
    // was last given per screen (lockData), which the cards draw
    readonly property var lockInfo: page && page.lock ? page.lock : null
    readonly property var lockFaces: lockInfo ? lockInfo.faces : []
    readonly property string lockFace: draft.lockFace !== undefined ? draft.lockFace : lockInfo ? lockInfo.current : ""
    readonly property bool lockDepth: lockFace !== "plasma" && (draft.lockDepth !== undefined ? draft.lockDepth : !!(lockInfo && lockInfo.depth))
    WatchedJson { id: lockLast; path: tm.lockInfo ? tm.lockInfo.last : "" }
    readonly property var lockData: lockLast.value
    function lockName(id) { const f = lockFaces.find(x => x.id === id); return f ? f.name : id === "plasma" ? "Plasma's own" : "" }
    function setLockFace(id) {
        if (lockFace === id) return
        setDraft("lockFace", id, false)
        run("live:lockface", riceCmd(["lockscreen", id]), { draftKeys: ["lockFace"] })
    }
    function setLockDepth(on) {
        if (lockDepth === on) return
        setDraft("lockDepth", on, false)
        run("live:lockdepth", riceCmd(["lockscreen", "depth", on ? "on" : "off"]), { draftKeys: ["lockDepth"] })
    }
    // the launcher goes, then the screen locks
    function lockNow() {
        if (Shell.debug) { console.warn("ATOM theme run loginctl lock-session"); return }
        launcher.close(true)
        sh.exec("lock", ["loginctl", "lock-session"])
    }
    function setAccent(role, hex) {
        if (role.startsWith("place:")) { setPlace(role.slice(6), "tint", hex); return }     // a material's colour (the same editor)
        if (role.startsWith("kb:")) {       // a keyboard's own colour (the accent editor, reused)
            const id = role.slice(3)
            setDraft("kb:" + id + ":colour", hex); setDraft("kb:" + id + ":mode", "manual"); setDraft("kb:" + id + ":effect", "static"); setDraft("kb:" + id + ":on", true)
            run("live:kb", ["python3", sh.home + "/.config/plasma-rice/bin/rgb.py", "set", id, "--mode", "manual", "--effect", "static", "--colour", hex, "--on", "true"])
            return
        }
        setDraft("accent:" + role, hex)
        run("live:accent", riceCmd(["theme", "set", "--screen", target, "--" + role, hex]))
    }
    // the hand-picked colours stay with the screen's next wallpaper (settings displays.<id>.keep_colours, off)
    readonly property bool keepColours: draft.keepColours !== undefined ? draft.keepColours : targets.length > 0 && targets.every(s => s.keepColours)
    function setKeepColours(on) {
        setDraft("keepColours", on, false)
        run("live:keepcolours", riceCmd(["theme", "keep", on ? "on" : "off", "--screen", target]), { draftKeys: ["keepColours"] })
    }
    // the three accents back to the wallpaper's, in one go
    function resetAccents() {
        for (const r of ["primary", "secondary", "tertiary"]) setDraft("accent:" + r, undefined)
        run("live:accent", riceCmd(["theme", "set", "--screen", target, "--primary", "auto", "--secondary", "auto", "--tertiary", "auto"]))
    }
    function setIntensity(v) {
        v = Math.round(Math.max(0.3, Math.min(1.5, v)) * 10) / 10
        setDraft("intensity", v, false)
        run("live:intensity", riceCmd(["theme", "set", "--screen", target, "--intensity", String(v)]), { draftKeys: ["intensity"] })
    }
    // a keyboard: the screen it follows ("lead" = the theme's), its brightness, on or off
    function setFollow(id, to) {
        setDraft("kb:" + id + ":follow", to)
        run("live:follow:" + id, ["python3", sh.home + "/.config/plasma-rice/bin/rgb.py", "set", id, "--follow", to], { draftKeys: ["kb:" + id + ":follow"] })
    }
    function setKbBright(id, v) {
        v = Math.max(0, Math.min(100, Math.round(v)))
        setDraft("kb:" + id + ":brightness", v, false)
        run("live:kbright:" + id, ["python3", sh.home + "/.config/plasma-rice/bin/rgb.py", "set", id, "--brightness", String(v)], { draftKeys: ["kb:" + id + ":brightness"] })
    }
    function kbPower(id, on) {
        setDraft("kb:" + id + ":on", on)
        run("live:kbon:" + id, ["python3", sh.home + "/.config/plasma-rice/bin/rgb.py", "set", id, "--on", String(on)])
    }
    // A keyboard's one-time setup: the password prompt is a window on the desktop, so the launcher makes way for it; how it
    // went comes as a notification (rgb.py setup)
    function setupKeyboard() {
        if (Shell.debug) { console.warn("ATOM theme keyboard setup"); return }
        sh.connectSource('setsid -f python3 "$HOME/.config/plasma-rice/bin/rgb.py" setup >/dev/null 2>&1 #kbsetup')
        launcher.close(true)
    }
    // Modules: on or off, and the options that change how they look (`look` in their module.json)
    function setModuleEnabled(id, on) {
        setDraft("mod:" + id + ":enabled", !!on)
        run("live:mod:" + id, riceCmd(["modules", on ? "enable" : "disable", id]))
    }
    function setModuleOption(id, key, val) {
        setDraft("mod:" + id + ":opt:" + key, val)
        run("live:mod:" + id + ":" + key, riceCmd(["modules", "set", id, key, String(val)]))
    }
    function modDraft(id) {
        const prefix = "mod:" + id + ":opt:"
        const cfg = {}
        for (const k in draft) if (k.startsWith(prefix)) cfg[k.slice(prefix.length)] = draft[k]
        return { enabled: draft["mod:" + id + ":enabled"], config: cfg }
    }
    function resetAccent(role) {
        if (role.startsWith("place:")) { setPlace(role.slice(6), "tint", "auto"); return }
        if (role.startsWith("kb:")) {       // "Automatic": back to following its screen
            const id = role.slice(3)
            setDraft("kb:" + id + ":mode", "auto")
            run("live:kb", ["python3", sh.home + "/.config/plasma-rice/bin/rgb.py", "set", id, "--mode", "auto", "--on", "true"])
            return
        }
        setDraft("accent:" + role, undefined)
        run("live:accent", riceCmd(["theme", "set", "--screen", target, "--" + role, "auto"]))
    }
    readonly property real intensity: { const d = draft.intensity; if (d !== undefined) return d; const ov = here().overrides || {}; return ov.intensity !== undefined && ov.intensity !== "auto" ? Number(ov.intensity) : 1 }
    // the screen whose colours are shown: the one being edited (every screen: the launcher's own)
    function here() { const n = target === "all" ? screenName : target; return screens.find(s => s.name === n) || screens.find(s => s.name === screenName) || screens.find(s => s.main) || screens[0] || {} }
    // the saved looks: their names' length is rice.py's (it trims them the same way)
    readonly property int nameLen: (page && page.presetLen) || 24
    function savePreset(name) { const n = String(name || "").trim().slice(0, nameLen); if (n) run("save", riceCmd(["preset", "save", n])) }
    function deletePreset(name) { run("delete:" + name, riceCmd(["preset", "delete", name])) }
    function suggestName() {
        const used = (page ? page.presets : []).map(p => p.name)
        const base = Qt.formatDate(new Date(), "MMM d").toLowerCase()
        let n = base, i = 2
        while (used.indexOf(n) >= 0) n = base + " " + i++
        return n.slice(0, nameLen)
    }
    // A page of Atom Settings, which opens over the desktop: the launcher makes way. (setsid: this page's own commands
    // end with it.)
    function openSettings(settingsPage) {
        if (Shell.debug) { console.warn("ATOM theme settings", settingsPage); return }
        sh.connectSource('setsid -f "$HOME/.config/plasma-rice/bin/systemsettings" ' + settingsPage + ' #settings')
        launcher.close(true)
    }
    // the page's buttons that aren't items: a random wallpaper, the folder, the taskbar's Automatic size, ...
    function tool(id) {
        if (id === "walls:random") run(id, riceCmd(["random", "--screen", target]))
        else if (id === "walls:folder") { if (page && page.dir) Qt.openUrlExternally("file://" + page.dir) }
        else if (id === "modules:settings") openSettings("atom_features")
        else if (id === "bar:edit") editBar()
        else if (id === "lock:now") lockNow()
        else if (id === "ui:auto") {        // the taskbar's size on each screen's standard size, or the same everywhere
            const ui = page && page.ui || {}
            const on = !(draft["ui:auto"] ?? !!ui.auto)
            setDraft("ui:auto", on)
            run("live:uiauto", riceCmd(["ui", "set", "--auto", String(on)]))
        }
        else if (id === "ui:own") {         // this screen keeps its own taskbar size, or follows the global slider
            const ui = page && page.ui || {}
            const sc = uiScreen
            if (!sc) return
            const was = draft["ui:own"] !== undefined ? draft["ui:own"] : sc.own
            const on = !(was !== null && was !== undefined && Number(was) > 0)
            const v = on ? Math.round(Math.round(Math.max(0.8, Math.min(1.8, Number(sc.size || 1))) / 0.05) * 0.05 * 100) / 100 : null
            const d = Object.assign({}, draft)
            d["ui:own"] = v
            delete d["slider:tsize"]
            draft = d
            build()
            run("live:uiown", riceCmd(["ui", "set", "--screen", sc.name, "--own", on ? String(v) : "auto"]))
        }
    }
    // a fresh answer from rice.py / rgb.py replaces what was shown while on its way
    onPageRawChanged: if (!busy && !hasLive) {
        // Keep in-flight Prefs-watched lsize draft until onHomeSizeChanged drops it (avoids 60ms WatchedJson snap-back)
        const d = {}
        if (draft["slider:lsize"] !== undefined) d["slider:lsize"] = draft["slider:lsize"]
        draft = d
    }
    onLightsRawChanged: if (!busy && !hasLive) {       // the keyboards' answer replaces what was shown on its way
        const d = {}; for (const k in draft) if (!k.startsWith("kb:")) d[k] = draft[k]; draft = d
    }

    function screenLabel(name) { const sc = screens.find(x => x.name === name || x.id === name); return sc ? sc.label : name }
    function moodLabel() { const ov = here().overrides || {}; return ov.mood ? ov.mood[0].toUpperCase() + ov.mood.slice(1) : "Automatic colours" }
    function kbDraft(id) {
        const o = {}
        for (const k of ["on", "mode", "style", "effect", "follow", "brightness", "colour"]) if (draft["kb:" + id + ":" + k] !== undefined) o[k] = draft["kb:" + id + ":" + k]
        return o
    }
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
        if (busy) return
        setDraft("material", { target: target, parts: parts, style: style })
        run("material:" + style, riceCmd(["material", "--screen", target, "--part", parts.join(","), style]), { draftKeys: ["material"] })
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
        if (busy) return
        setDraft("material", { target: target, parts: [materialPlace], style: m.material })
        run("mix:" + m.id, riceCmd(["material", "mix"].concat(target === "all" ? [] : ["--screen", target], ["wear", m.id, area])), { draftKeys: ["material"] })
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
    // the names of the materials the edited screens wear on the places `ps`, each once
    function materialsOn(ps) {
        const out = []
        for (const s of targets) for (const p of ps) { const n = materialNames[wearing(s)[p]]; if (n && out.indexOf(n) < 0) out.push(n) }
        return out
    }
    // ------------------------------------------------------------------ the rows
    function fileName(p) { return p ? String(p).split("/").pop() : "" }
    // the part of look `p` that goes on screen `name`
    function lookOn(p, name) {
        const l = p.layout || [], pl = p.plan && p.plan[name]
        return l.find(e => pl && e.id === pl.from) || l.find(e => e.main) || l[0] || null
    }
    // this desk as a look: what saving it would keep, as far as its card shows it
    readonly property var deskLook: ({ layout: screens.map(s => Object.assign({}, s, { materials: wearing(s), bar: (barInfo.screens || {})[s.name] })) })
    function build() {
        if (!page) return
        const out = []
        const here = tm.here()
        // themes: whole looks, every screen's wallpaper and hand-picked colours
        const looks = page.presets.map(p => ({
            kind: "look", key: "look:" + p.name, name: p.name, preset: p, current: !!p.current,
            layout: (p.layout || []).map(e => ({ x: e.x, y: e.y, w: e.w, h: e.h, main: e.main, thumb: e.thumb })),
            thumb: (p.thumbs && (p.thumbs[screenName] || Object.values(p.thumbs)[0])) || "",
            image: (tm.lookOn(p, screenName) || {}).image || "", colours: (tm.lookOn(p, screenName) || {}).colours || null,
            meta: [(p.layout || []).length + " screens", p.current ? "On screen now" : ""].filter(Boolean),
            desc: "Every screen's wallpaper and hand-picked colours, together. Screens it doesn't know mirror the main one.",
        }))
        looks.push({ kind: "save", key: "save", name: "Save this look", meta: [], desc: "Keep everything on this page but Modules under a name, to come back to in one step." })
        out.push({ id: "looks", title: "Saved looks", items: looks })
        // the collection
        const on = name => screens.filter(s => fileName(s.image) === name).map(s => s.label)
        const walls = page.walls.map((w, i) => ({
            kind: "wall", key: "wall:" + w.name, name: "", file: w.name, path: page.dir + "/" + w.name, thumb: w.thumb, n: i + 1,
            onScreens: on(w.name), current: targets.some(s => fileName(s.image) === w.name),
            meta: on(w.name).length ? ["On the " + on(w.name).join(" and ")] : [], desc: w.name,
        }))
        out.push({ id: "walls", title: "Wallpapers", items: walls })
        // colours: the wallpaper's own, a mood, or an accent of your own
        const ov = here.overrides || {}
        const mood = ov.mood || "auto"
        const colours = [{ kind: "colours-auto", key: "colours:auto", name: "Automatic", current: Object.keys(ov).length === 0,
                           meta: ["From the wallpaper"], desc: "The wallpaper's own colours: its mood and three accents, read when it's set." }]
        const moodWords = { neon: "Saturated accents that glow.", soft: "Pastel accents, gentle on the eyes.", light: "Light surfaces with deep accents.",
                            void: "Near black, one quiet accent.", graphite: "Neutral greys; colour only where it matters." }
        for (const m of page.moods || [])
            colours.push({ kind: "mood", key: "mood:" + m, mood: m, name: m[0].toUpperCase() + m.slice(1), current: mood === m,
                           meta: [mood === m ? "Hand-picked" : "A mood"], desc: moodWords[m] || "" })
        for (const r of ["primary", "secondary", "tertiary"])
            colours.push({ kind: "accent", key: "accent:" + r, role: r, name: r[0].toUpperCase() + r.slice(1), hex: draft["accent:" + r] || String(tm.rice[r]),
                           current: !!ov[r], meta: [ov[r] ? "Hand-picked" : "From the wallpaper"],
                           desc: "Pick your own to mismatch on purpose; a new wallpaper on that screen brings the automatic one back." })
        out.push({ id: "colours", title: "Colours", items: colours })
        // what the screen's surfaces are made of: a card per material (which one a place wears: `wearing`)
        out.push({ id: "materials", title: "Materials", items: materialCatalog.map(m => ({
            kind: "material", key: "material:" + m.id, style: m.id, name: materialNames[m.id], desc: m.desc || "", meta: [],
            user: !m.builtin, author: m.author || "", current: false })) })
        // the sizes, each a slider in steps of 0.05 on each screen's standard size (how big a pixel looks from where
        // you sit): the launcher's, the top bar's, the taskbar's (ui: also the same size everywhere, "Automatic" off)
        const ui = page.ui || {}
        const Sl = (key, kind, name, v, def, desc, meta, defLabel) => ({
            kind: kind, key: key, slider: true, name: name, v: v,
            min: Math.min(0.6, Math.floor(v * 20) / 20),
            max: Math.max(2.0, Math.ceil(v * 20) / 20),
            step: 0.05, def: def, defLabel: defLabel || "Standard", current: false, meta: meta, desc: desc,
        })
        const lnow = draft["slider:lsize"] ?? launcher.homeSize
        out.push({ id: "lsize", title: "Launcher size", items: [
            Sl("lsize", "lsize", "Launcher size", lnow, 1.0, "This launcher and its pages on every screen, on each screen's standard size. The desktop keeps its own sizes.",
               [sizeText(lnow), "Each screen's standard size × this"]) ] })
        // which launcher this is (settings launcher.style): picking the other closes this one and opens it (main.qml restyle)
        const ls = Shell.styleOverride || Prefs.launcherStyle
        const L = (style, name, desc) => ({ kind: "launcherstyle", key: "lstyle:" + style, style: style, name: name, current: ls === style,
                                            meta: [ls === style ? "Now" : "Opens at once"], desc: desc })
        out.push({ id: "lstyle", title: "Launcher style", items: [
            L("simplified", "Simplified", "Rows of your apps and games under a big picture of the one in focus."),
            L("atom", "Atom's", "Your apps as an atom: rings round a glass core you turn, games as banners, your wallpapers as a colour wheel."),
        ] })
        // the focus's highlight (Rice Selector: settings selector.style): the built-in styles, then the user's own
        const sn = Prefs.selectorStyle, sels = ((page.selector || {}).styles || [])
        out.push({ id: "selector", title: "Selector", items: sels.map(st => ({
            kind: "selector", key: "selector:" + st.id, style: st.id, name: st.name, current: sn === st.id, user: !st.builtin,
            meta: [sn === st.id ? "Now" : st.builtin ? "The launcher and Atom Settings" : "Yours"], desc: st.description || "" })) })
        // the top bar (Glimpse's band): its own size
        const tnow = draft["slider:top"] ?? ((page.top || {}).size || 1.05)
        out.push({ id: "top", title: "Top bar size", items: [
            Sl("top", "top", "Top bar size", tnow, 1.05, "The bar at the top of every screen: its strip and the window shelf it opens, on each screen's standard size.",
               [sizeText(tnow), "Each screen's standard size × this"], "Default") ] })
        // the taskbar's size (its popups and the desk's clocks follow it). If the screen being edited has a size of its
        // own (displays.<id>.size), the slider edits that one; the "Its own size" toggle switches between the two.
        const uiScr = tm.uiScreen
        const ownRaw = draft["ui:own"] !== undefined ? draft["ui:own"] : (uiScr ? uiScr.own : null)
        const ownOn = ownRaw !== null && ownRaw !== undefined && Number(ownRaw) > 0
        const ownLabel = uiScr ? uiScr.label : ""
        const auto = draft["ui:auto"] ?? !!ui.auto
        const bnow = draft["slider:tsize"] ?? (ownOn ? Number(ownRaw) : (ui.size || 1))
        const bDef = ownOn ? (uiScr && uiScr.standard ? uiScr.standard : 1.0) : 1.0
        const otherOwn = (ui.screens || []).filter(x => x.own && (!uiScr || x.name !== uiScr.name))
            .map(x => String(x.label) + " keeps its own " + sizeText(x.own))
        const tsizeItem = Object.assign(Sl("tsize", "tsize", "Taskbar size", bnow, bDef,
               ownOn ? ("The " + ownLabel + "'s own size. Turn off Its own size to follow every screen.")
                     : (auto ? "The taskbar, its popups and the desk's clocks, on each screen's standard size."
                             : "The taskbar, its popups and the desk's clocks, this size on every screen.")
                       + (otherOwn.length ? " (" + otherOwn.join(", ") + ".)" : ""),
               [sizeText(bnow), ownOn ? (ownLabel + " only") : auto ? "Each screen's standard size × this" : "The same on every screen"],
               ownOn ? "Standard" : auto ? "Standard" : "1×"),
               { own: ownOn, screen: uiScr ? uiScr.name : screenName, screenLabel: ownLabel, otherOwn: otherOwn,
                 min: Math.min(0.8, Math.floor(bnow * 20) / 20), max: Math.max(1.8, Math.ceil(bnow * 20) / 20) })
        out.push({ id: "tsize", title: "Taskbar size", items: [tsizeItem],
            tools: [{ id: "ui:auto", kind: "toggle", icon: "auto_awesome", label: "Automatic", on: auto,
                      tip: auto ? "On: each screen at its standard size × this" : "Off: this size on every screen" },
                    { id: "ui:own", kind: "toggle", icon: "desktop_windows", label: "Its own size", on: ownOn,
                      screenLabel: ownLabel,
                      tip: ownOn ? ("On: only the " + ownLabel + " uses this size") : ("Off: the " + ownLabel + " follows the global size") }] })
        // keyboard lighting: one row per keyboard, each its own: which screen it follows (its colours come from that
        // screen's palette), how it shows them (styles), or its own effect and colour (manual), its brightness, on/off
        const kbs = tm.lights && tm.lights.devices ? tm.lights.devices : []
        for (const d of kbs) {
            const ds = Object.assign({}, d.settings || {}, kbDraft(d.id))
            const on = ds.on !== false, auto = ds.mode === "auto"
            const short = d.id === "laptop" ? "Laptop" : String(d.name || d.id).split(" ")[0]
            const follow = ds.follow || "lead"
            const fname = follow === "lead" ? "the theme's screen" : "the " + screenLabel(follow)
            const items = []
            const styleWords = { solid: ["Match screen", "The screen's accent, solid."], gradient: ["Gradient", "The screen's two accents across the keys."],
                                 breathe: ["Breathing", "The screen's accents, slowly brighter, then dimmer."], starlight: ["Starlight", "The accents twinkling, key by key."] }
            for (const st of d.styles || []) {
                const w = styleWords[st.id] || [st.name, ""]
                items.push({ kind: "kb", key: "kb:" + d.id + ":style:" + st.id, dev: d.id, name: w[0], effect: st.id === "solid" ? "auto" : st.id,
                             args: ["--mode", "auto", "--style", st.id, "--on", "true"], current: on && auto && ds.style === st.id,
                             meta: [on && auto && ds.style === st.id ? "Now" : "From " + fname], desc: w[1] + " It follows " + fname + "." })
            }
            const effWords = { static: null, spectrum: ["Spectrum", "Every colour in turn."], wave: ["Rainbow wave", "A rainbow rolling across the keys."],
                               reactive: ["Reactive", "Keys light up as you type."], pulse: ["Pulse", "Your colour, pulsing."] }
            for (const ef of d.effects || []) {
                const w = effWords[ef.id]
                if (!w || ef.colours > 1) continue      // (colour effects come through "Your colour"; two-colour ones are the styles')
                items.push({ kind: "kb", key: "kb:" + d.id + ":fx:" + ef.id, dev: d.id, name: w[0], effect: ef.id === "wave" ? "spectrum" : ef.id,
                             args: ["--mode", "manual", "--effect", ef.id, "--on", "true"], current: on && !auto && ds.effect === ef.id,
                             meta: [on && !auto && ds.effect === ef.id ? "Now" : "Its own"], desc: w[1] })
            }
            const mine = on && !auto && ds.effect === "static"
            items.push({ kind: "accent", key: "kb:" + d.id + ":colour", role: "kb:" + d.id, dev: d.id, name: "Your colour", editTitle: short + " keyboard colour",
                         hex: ds.colour || "#ff3355", current: mine, meta: [mine ? "Now" : "Its own"],
                         desc: "One colour of your own on the " + short.toLowerCase() + " keyboard, whatever the screens wear." })
            items.push({ kind: "kb", key: "kb:" + d.id + ":off", dev: d.id, name: "Off", effect: "off", args: ["--on", "false"], current: !on,
                         meta: [!on ? "Now" : ""].filter(Boolean), desc: "Dark." })
            out.push({ id: "kb-" + d.id, title: short + " keyboard", items: d.ready ? items : [] })
        }
        rows = out
        rev++
    }
    onTargetChanged: build()
    // Dropping slider:lsize does not call build() so GPU-shader cards stay instantiated while zooming
    Connections { target: tm.launcher; function onHomeSizeChanged() { tm.dropDraft("slider:lsize", tm.launcher.homeSize) } }
    Connections {
        target: Prefs
        function onLauncherStyleChanged() {
            if (tm.busy === "live:undo" || tm.busy === "live:redo") tm.launcher.restyle(Prefs.launcherStyle)      // (the other launcher is back)
            tm.build()
        }
        function onSelectorStyleChanged() { tm.build() }
        function onUserMaterialsChanged() { tm.build() }
        function onModulesChanged() { if (tm.draft.depth !== undefined && tm.draft.depth === Prefs.moduleEnabled("depth", false)) { const d = Object.assign({}, tm.draft); delete d.depth; tm.draft = d } }
        function onDeskBackingChanged() { if (tm.draft.backing === Prefs.deskBacking) { const d = Object.assign({}, tm.draft); delete d.backing; tm.draft = d } }
        function onDeskDateChanged() { if (tm.draft.date === Prefs.deskDate) { const d = Object.assign({}, tm.draft); delete d.date; tm.draft = d } }
        function onBarFollowChanged() { if (tm.draft.follow === Prefs.barFollow) { const d = Object.assign({}, tm.draft); delete d.follow; tm.draft = d } }
        function onBarGpusChanged() { if (tm.draft.gpus === Prefs.barGpus) { const d = Object.assign({}, tm.draft); delete d.gpus; tm.draft = d } }
    }
}
