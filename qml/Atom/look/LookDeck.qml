pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Atom.Native
import AtomBar
import Rice

// The look deck: how the desktop looks, tried on the desktop itself (`rice.py look edit`, the launcher's Theme page and search, the
// taskbar editor; Shell kind "look", one screen's). A low deck over everything, clear of the taskbar it changes. Along its top the
// surfaces, on its left what there is to choose about the one shown, on its right the answers. What's lit is worn at once
// (Prefs.trying, Bar.styleOverride); its command follows when you rest (LookModel), and then what was tried on goes, as the real
// thing says the same. Everything stays when you leave; Undo takes back the last thing (atom/undo.py: a row walked is one step).
// A saved look or a step back brings wallpapers and colours too, so it waits for Enter.
// The launcher, the Control Center and the on-screen keyboard come up behind it on their tabs (Shell.showBehind); on Windows the
// open windows wear it, or a sample when there are none.
// The pointer; the keys (Tab a surface, up and down a question, left and right an answer, Ctrl+Z, Esc); a controller (LB RB, the
// D-pad, X undo, Y the screens, B). Hints show only the input in use.
// Under the nested tests (Shell.debug) no command runs, and it logs "ATOM look {json}" whenever its state changes.
Item {
    id: win
    required property Window window             // LookWindow, a screen's size
    required property string screenName
    signal gone()

    readonly property bool wanted: Shell.kind === "look" && Shell.screen === win.screenName

    // ---- its look ----
    RicePalette { id: colours; output: win.screenName }
    readonly property RicePalette pal: colours
    readonly property color ink: win.pal.fg
    readonly property color ink2: win.pal.fgDim
    readonly property color lens: win.pal.light ? C.mix(win.pal.primary, win.pal.fg, 0.3) : C.mix(win.pal.fg, win.pal.primary, 0.14)
    readonly property color glass1: C.alpha(win.ink, 0.07)
    readonly property color glass2: C.alpha(win.ink, 0.13)
    // drawn on 2226 x 1252 logical px: as big as this screen's own size says, as far as it fits
    readonly property real k: Math.max(0.5, Math.min(win.width / 1640, win.height / 930, Math.max(win.pal.uiScale, win.width / 2226)))
    function d(n) { return Math.round(n * win.k) }
    FontLoader { id: hubot; source: Qt.resolvedUrl("../../../plasmoids/com.viviatech.launcher/contents/fonts/HubotSans.ttf") }
    readonly property string display: hubot.status === FontLoader.Ready ? hubot.name : Tokens.font.display
    readonly property string sans: Tokens.font.ui

    // ---- what it knows and does ----
    LookModel {
        id: looks
        screenName: win.screenName
        onTurned: words => win.say(words + ".")
        onStatusChanged: if (status) win.say(status)
    }
    readonly property LookModel model: looks
    // (LookCard's: whose pictures and colours it draws with)
    readonly property RicePalette look: colours
    function colourOf(e) { return (looks.screens.find(s => s.id === e.id) || {}).colours || {} }
    readonly property bool several: Qt.application.screens.length > 1

    // ---- where it is: at the bottom, clear of the taskbar ----
    readonly property var myBars: Bars.list.filter(b => b.screenName === win.screenName)
    function barAt(edge) { return win.myBars.filter(b => b.edgeName === edge).reduce((n, b) => Math.max(n, b.horizontal ? b.height : b.width), 0) }
    readonly property rect room: Qt.rect(win.barAt("left"), 0, win.width - win.barAt("left") - win.barAt("right"), win.height - win.barAt("bottom"))
    readonly property real floor: deck.y - win.d(10)
    Binding { target: Shell; property: "deckTop"; value: win.floor; when: win.wanted; restoreMode: Binding.RestoreNone }

    // ---- open, close ----
    property real progress: 0
    property bool fresh: true
    NumberAnimation { id: openClock; target: win; property: "progress"; to: 1; duration: Math.max(1, Tokens.ms(460) * (1 - win.progress)); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
    NumberAnimation { id: closeClock; target: win; property: "progress"; to: 0; duration: Math.max(1, Tokens.ms(240) * win.progress); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmOut; onFinished: win.leaveWhenDone() }
    Connections { target: win.window; enabled: win.fresh; function onFrameSwapped() { win.fresh = false; openClock.restart(); behindSoon.restart() } }
    onWantedChanged: {
        if (win.wanted) { closeClock.stop(); win.goAsked(); openClock.restart(); behindSoon.restart(); keys.forceActiveFocus() }
        else { win.flush(); openClock.stop(); closeClock.restart() }
    }
    Connections { target: Shell; function onArgsChanged() { if (win.wanted) win.goAsked() } }
    // where it was asked to open (Shell.tryOn)
    function goAsked() {
        const a = Shell.args || {}
        if (a.tab) win.goTo(String(a.tab))
        if (a.ask) win.asked = Object.assign({}, win.asked, { [win.tab]: a.ask })
        if (a.all && win.several) looks.target = "all"
    }
    Component.onCompleted: { win.goAsked(); looks.reload(); keys.forceActiveFocus() }
    Component.onDestruction: win.takeOff()
    // to the taskbar editor, on this screen's bar
    function arrange() { win.flush(); Editor.edit(win.myBars[0] || null) }
    function done() { win.flush(); Shell.close("look", true) }
    // (its last command may still be running: what's tried on stays until the desktop says the same)
    function leaveWhenDone() { if (!win.wanted && win.progress <= 0 && win.idle && !settle.running) win.gone() }

    // ---- the surfaces, their questions ----
    readonly property var tabs: [{ id: "whole", name: "Whole look" }, { id: "taskbar", name: "Taskbar", part: "taskbar" }, { id: "strip", name: "Top strip" },
                                 { id: "launcher", name: "Launcher", part: "launcher", behind: "launcher" }, { id: "panels", name: "Panels", part: "panels", behind: "control" },
                                 { id: "windows", name: "Windows", part: "windows" }, { id: "keyboard", name: "Keyboard", part: "keyboard", behind: "keyboard" }]
    property string tab: "whole"
    readonly property var place: win.tabs.find(t => t.id === win.tab)
    readonly property string part: win.place.part || ""
    function option(key) { return ((looks.barStyle && looks.barStyle.options) || []).find(o => o.id === key && o.kind === "choice") || null }
    readonly property var questions: win.tab === "whole" ? [{ id: "ready", name: "Atom's looks" }, { id: "saved", name: "Your looks" }, { id: "lately", name: "Worn lately" }]
        : win.tab === "strip" ? [{ id: "strip", name: "Look" }, { id: "stripsize", name: "Size" }, { id: "fine", name: "Fine tune" }]
        : win.tab !== "taskbar" ? [{ id: "material", name: "Material" }, { id: "fine", name: "Fine tune" }]
        : [{ id: "style", name: "Style" }, { id: "material", name: "Material" }].concat(win.option("corner") ? [{ id: "corner", name: "Corners" }] : [],
              win.option("gap") ? [{ id: "gap", name: "Spacing" }] : [], [{ id: "size", name: "Size" }, { id: "fine", name: "Fine tune" }])
    property var asked: ({})                    // tab -> the question it was left on
    readonly property string question: win.questions.some(q => q.id === win.asked[win.tab]) ? win.asked[win.tab] : win.questions[0].id
    function goTo(tab) {
        if (!win.tabs.some(t => t.id === tab)) tab = "whole"
        if (tab === win.tab) return
        win.flush()
        win.tab = tab
        behindSoon.restart()
    }
    function stepTab(dir) { win.goTo(win.tabs[(win.tabs.findIndex(t => t.id === win.tab) + dir + win.tabs.length) % win.tabs.length].id) }
    function ask(q) {
        if (q === win.question) return
        win.flush()
        win.asked = Object.assign({}, win.asked, { [win.tab]: q })
    }
    function stepQuestion(dir) {
        const i = win.questions.findIndex(q => q.id === win.question) + dir
        if (i >= 0 && i < win.questions.length) win.ask(win.questions[i].id)
    }
    // what's shown behind: a moment after the tab, so walking past one doesn't bring it up
    Timer { id: behindSoon; interval: 260; onTriggered: if (win.wanted) Shell.showBehind(win.place.behind || "", win.floor) }

    // ---- which screens: this one or every one; some things only exist for all of them ----
    readonly property bool everywhere: win.tab === "strip" || (win.tab === "whole" && win.question !== "ready") || (!!fine.item && fine.item.everywhere)
    readonly property bool all: win.several && looks.target === "all"
    function setAll(on) { if (win.several && !win.everywhere) { win.flush(); looks.target = on ? "all" : win.screenName } }

    // ---- the answers ([{ id, name, line: what it is, kind, value, press: it waits for Enter }]) ----
    readonly property var barSizes: [["Small", 0.85], ["Normal", 1], ["Large", 1.25], ["Huge", 1.6]]
    readonly property var stripSizes: [["Small", 0.85], ["Normal", 1.05], ["Large", 1.3], ["Huge", 1.6]]
    function sizes(kind, list, now, lines) {
        const near = list.find(s => Math.abs(s[1] - now) < 0.02)
        if (near) now = near[1]
        const out = list.map(s => ({ id: s[1].toFixed(2), name: s[0], line: looks.sizeText(s[1]) + (lines[s[0]] ? ". " + lines[s[0]] : ""), kind: kind, value: s[1] }))
        if (!out.some(a => a.id === now.toFixed(2)))
            out.push({ id: now.toFixed(2), name: looks.sizeText(now), line: "The size you set yourself.", kind: kind, value: now })
        return out.sort((a, b) => a.value - b.value)
    }
    function nearest(list, now) { const s = list.find(x => Math.abs(x[1] - now) < 0.02); return (s ? s[1] : now).toFixed(2) }
    function time(at) { const t = new Date(at * 1000); return (t.toDateString() === new Date().toDateString() ? "" : Region.date(t, "ddd") + " ") + Region.time(t) }
    function madeBy(thing) { const a = Things.addon(thing.addon); return a && a.by ? " By " + a.by + "." : "" }        // (nothing for Atom's own)
    function answersNow() {
        switch (win.question) {
        case "ready": return looks.ready.map(r => ({ id: r.id, name: r.name, line: r.desc, kind: "look", value: looks.readyLook(r) }))
        case "saved": return ((looks.page && looks.page.presets) || []).map(p => ({ id: p.name, name: p.name, line: "It brings its wallpapers and colours too.", kind: "look", value: p, press: true }))
        case "lately": return looks.before.filter((s, i, all) => !i || JSON.stringify(all[i - 1].desk.look) !== JSON.stringify(s.desk.look))
            .map(s => ({ id: String(s.id), name: win.time(s.at), line: "How everything was before " + s.what + ".", kind: "look", value: s.desk.look, press: true }))
        case "style": return looks.barStyles.map(s => ({ id: s.key, name: s.name, line: s.line || "", kind: "style", value: s.preview || {} }))
        case "material": return looks.materialList.map(m => ({ id: m.key, name: m.name, line: (m.line || "") + win.madeBy(m), kind: "material", material: m.key }))
            .concat(Prefs.mixes.map(m => ({ id: "mix:" + m.id, name: m.name, line: "Your mix, with " + looks.materialNames[m.material] + ".", kind: "material", material: m.material, mix: m.id })))
        case "corner": case "gap": return win.option(win.question).of.map(v => ({ id: v, name: win.option(win.question).names[v], line: Words.shapeLine(v), kind: win.question, value: v }))
        case "size": return win.sizes("size", win.barSizes, win.sizeNow, { Normal: "What suits this screen and how far away it is.", Huge: "For a screen across the room." })
        case "strip": return [{ id: "pills", name: "Pills", line: "A pill for each open window.", kind: "strip", value: "pills" }, { id: "line", name: "Line", line: "Thinner, for games and films.", kind: "strip", value: "line" },
                              { id: "off", name: "Hidden", line: "Nothing at the top of the screen.", kind: "strip", value: "off" }]
        case "stripsize": return win.sizes("stripsize", win.stripSizes, looks.topSizeValue, { Normal: "What suits this screen and how far away it is." })
        }
        return []
    }
    // (the same ones as before keep their cards)
    property var answers: []
    property string answersKey: ""
    readonly property var answersFresh: win.answersNow()
    onAnswersFreshChanged: win.takeAnswers()
    function takeAnswers() {
        const key = win.tab + "/" + win.question + JSON.stringify(win.answersFresh)
        if (key === win.answersKey) return
        const other = !win.answersKey.startsWith(win.tab + "/" + win.question)
        win.answersKey = key
        win.answers = win.answersFresh
        if (other || !win.answers.some(a => a.id === win.litId)) win.relight()
    }
    readonly property string usedId: {
        switch (win.question) {
        case "ready": { const r = looks.ready.find(x => looks.wearsReady(x)); return r ? r.id : "" }
        case "saved": { const p = ((looks.page && looks.page.presets) || []).find(x => x.current); return p ? p.name : "" }
        case "style": return looks.barNow ? looks.barNow.style : ""
        case "material": {
            const id = Prefs.material(win.pal, win.part), m = Prefs.mixes.find(x => Object.keys(x.adds).length && Prefs.wearsMix(x, win.part, win.pal))
            return m ? "mix:" + m.id : id
        }
        case "corner": case "gap": { const o = win.option(win.question); return o ? String(looks.barOption(o)) : "" }
        case "size": return win.nearest(win.barSizes, win.sizeNow)
        case "strip": return !looks.strip.showStrip ? "off" : looks.strip.glimpseStyle === "hairline" ? "line" : "pills"
        case "stripsize": return win.nearest(win.stripSizes, looks.topSizeValue)
        }
        return ""
    }
    property string litId: ""
    readonly property int litIndex: win.answers.findIndex(a => a.id === win.litId)
    readonly property var lit: win.answers[win.litIndex] || null
    function relight() { win.litId = win.usedId && win.answers.some(a => a.id === win.usedId) ? win.usedId : win.answers.length ? win.answers[0].id : "" }
    onUsedIdChanged: if (!win.pending && !(win.lit && win.lit.press)) win.relight()
    onQuestionChanged: win.takeAnswers()

    // ---- trying it on ----
    function tryOn(what) {
        const on = looks.target, was = Prefs.trying && Prefs.trying.on === on ? Prefs.trying : { on: on }
        const next = Object.assign({}, was)
        for (const k in what) next[k] = Object.assign({}, was[k] || {}, what[k])
        Prefs.trying = next
    }
    function tryStyle(id) { for (const b of Bars.list) if (looks.target === "all" || b.screenName === looks.target) b.styleOverride = id }
    function takeOff() {
        Prefs.trying = null
        for (const b of Bars.list) if (b.styleOverride) b.styleOverride = ""
    }
    property var pending: null                  // { key, run }: the command of what's lit, waiting for a rest
    property var ran: null                      // { key, at }: the last one that ran (atom/undo.py: the same again within 20 s is one step)
    function pend(key, run, soon) {
        if (win.pending && win.pending.key !== key) win.flush()
        win.pending = { key: key, run: run }
        settle.stop()
        rest.interval = soon ? 140 : 420
        rest.restart()
    }
    function flush() {
        rest.stop()
        const p = win.pending
        win.pending = null
        if (p) { win.ran = { key: win.tab + p.key, at: Date.now() }; p.run(); settle.restart() }
    }
    Timer { id: rest; onTriggered: win.flush() }
    readonly property bool idle: !win.pending && looks.busy === "" && !looks.hasLive
    onIdleChanged: if (win.idle) settle.restart(); else settle.stop()
    // the command has run and its files are read: the desktop wears it by itself now (a dry run changes nothing: it stays on)
    Timer {
        id: settle
        interval: 700
        onTriggered: {
            if (win.idle && !(Shell.debug && win.wanted)) win.takeOff()
            Qt.callLater(win.leaveWhenDone)
        }
    }
    function wear(a) {
        if (!a) return
        const v = a.value
        switch (win.question) {
        case "ready": {
            const r = looks.ready.find(x => x.id === a.id)
            win.tryOn({ set: Object.assign({}, r.set, ...Object.keys(Prefs.addsOf).map(Prefs.asItComes)), bar: r.bar.options })
            win.tryStyle(r.bar.style)
            win.pend("ready", () => looks.wearReady(r))
            break
        }
        case "saved": win.takeOff(); looks.run("live:look", looks.riceCmd(["look", "load", a.id])); win.say("Putting on “" + a.id + "”."); break
        case "lately": win.takeOff(); looks.undo(Number(a.id)); break
        case "style": win.tryStyle(a.id); win.pend("style", () => looks.setBarStyle(a.id)); break
        case "material": {
            const part = win.part, mix = a.mix ? Prefs.mixes.find(m => m.id === a.mix) : null
            win.tryOn({ set: mix ? Prefs.mixOn(mix, part) : { [part + ".material"]: a.material } })
            win.pend("material " + part, () => { if (mix) looks.wearMix(mix, part); else looks.wear(a.material, [part]) }, part === "windows")
            break
        }
        case "corner": case "gap": { const key = win.question; win.tryOn({ bar: { [key]: v } }); win.pend(key, () => looks.setBarOption(key, v)); break }
        case "size": win.pend("size", () => win.setSize(v), true); break
        case "strip": win.pend("strip", () => v === "off" ? looks.setStrip({ showStrip: false }, ["show=off"])
                                             : looks.setStrip({ showStrip: true, glimpseStyle: v === "line" ? "hairline" : "pills" }, ["show=on", "look=" + v]), true); break
        case "stripsize": win.pend("stripsize", () => looks.slide({ slider: true, key: "top", min: 0.6, max: 2, step: 0.05 }, v), true); break
        }
    }
    // the taskbar's size, counted from what's normal on the screen: this screen's own, or the one every screen without its own has
    readonly property bool ownSize: looks.ownSize
    readonly property real normalSize: (looks.uiScreen && Number(looks.uiScreen.standard)) || 1
    readonly property real sizeNow: looks.target !== "all" && (win.ownSize || !looks.autoSize) ? looks.tsizeValue / win.normalSize : looks.tsizeValue
    function setSize(v) {
        const own = looks.target !== "all" && (win.several || win.ownSize)
        const size = Math.round(v * (own || (looks.target !== "all" && !looks.autoSize) ? win.normalSize : 1) * 100) / 100
        if (own) looks.setDraft("ui:own", size, false)
        looks.slide({ slider: true, key: "tsize", min: 0.6, max: own ? 3.5 : 2.5, step: own ? 0.01 : 0.05, own: own, screen: win.screenName }, size)
    }
    function light(i) {
        const a = win.answers[i]
        if (!a || a.id === win.litId) return
        win.litId = a.id
        if (!a.press) win.wear(a)
    }
    function walk(dir) { win.light(Math.max(0, Math.min(win.answers.length - 1, win.litIndex + dir))) }
    // a click on one, or Enter on the lit one: worn, on every screen chosen even when it's what this one wears already
    function pick(i) {
        const a = win.answers[i]
        if (!a) return
        win.litId = a.id
        win.wear(a)
        win.flush()
    }
    function undo() {
        const fresh = win.pending && !(win.ran && win.ran.key === win.tab + win.pending.key && Date.now() - win.ran.at < 20000)
        rest.stop()
        win.pending = null
        win.takeOff()
        win.ran = null
        if (fresh) win.say("Taken back.")
        else if (looks.steps.length) looks.undo()
        win.relight()
    }
    function redo() { win.flush(); win.takeOff(); looks.redo() }

    // ---- what it says: about what's lit, or for a moment what just happened ----
    property string said: ""
    function say(words) { win.said = words; sayFor.restart(); Reader.say(keys, words) }
    Timer { id: sayFor; interval: 4000; onTriggered: win.said = "" }
    onLitIdChanged: win.said = ""
    readonly property string emptyLine: !looks.page ? (looks.unread ? "Atom didn't answer. Close this and try again." : "")
        : win.question === "saved" ? "None yet. The Theme page keeps the desktop as it is now under a name."
        : win.question === "lately" ? "Nothing has changed yet." : win.tab === "taskbar" && !looks.barNow ? "There's no taskbar of Atom's on this screen." : ""
    readonly property string line: win.said || win.aboutLit
    readonly property string aboutLit: {
        if (fine.item) return fine.item.line
        if (!win.lit) return ""
        const used = win.lit.id === win.usedId, how = win.input === "pad" ? "A" : win.input === "keys" ? "Enter" : "A click"
        if (win.lit.press && !used) return win.lit.line + " " + how + " puts it on."
        return win.lit.line + (win.all && !win.everywhere && used && !win.pending ? " " + how + " puts it on every screen." : "")
    }

    // ---- a screen reader: the surface, the question, the answer that's lit and what it is ----
    property var heard: []
    readonly property var spoken: !win.wanted ? [] : [win.place.name, (win.questions.find(q => q.id === win.question) || { name: "" }).name]
        .concat(fine.item ? fine.item.heard : win.lit ? [win.lit.name, win.aboutLit, win.lit.id === win.usedId ? "In use" : ""] : ["", win.emptyLine, ""])
    onSpokenChanged: tellSoon.restart()
    Timer { id: tellSoon; interval: 140; onTriggered: win.heard = Reader.place(keys, win.spoken, win.heard) }
    readonly property bool shown: win.wanted || win.progress > 0
    onShownChanged: if (win.shown) Reader.watch(win); else Reader.unwatch(win)

    // ---- input ----
    property string input: "pointer"            // pointer | keys | pad
    // The keys are its own while it's open. A window clicked beside it has them until the pointer or a controller is on the
    // deck again; the bare desktop has nothing to do with them, and gives them straight back.
    function takeKeys() { if (win.wanted && !win.window.active) win.window.requestActivate() }
    Timer { interval: 160; running: win.wanted && win.progress > 0 && !win.window.active && Windows.activeScreen === ""; onTriggered: win.takeKeys() }
    HoverHandler {
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.position
            if (last.x >= 0 && (Math.abs(p.x - last.x) > 2 || Math.abs(p.y - last.y) > 2)) { win.input = "pointer"; win.takeKeys() }
            last = p
        }
    }
    Connections {
        target: Gamepad
        enabled: win.wanted
        function onButton(name) { win.input = "pad"; win.takeKeys(); if (name === "north" && !win.overlaid) win.setAll(!win.all) }
    }
    readonly property bool overlaid: naming.open || colour.open
    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => win.key(event)
        // (something is up behind: the pointer is the deck's everywhere, and a click beside it does nothing there)
        MouseArea { anchors.fill: parent; enabled: !!win.place.behind; hoverEnabled: enabled }
    }
    function key(e) {
        win.input = Gamepad.sending ? "pad" : "keys"
        const k = e.key, ctrl = (e.modifiers & Qt.ControlModifier) !== 0
        e.accepted = true
        if (ctrl && k === Qt.Key_Y || ctrl && k === Qt.Key_Z && e.modifiers & Qt.ShiftModifier) win.redo()
        else if (ctrl && k === Qt.Key_Z || k === Qt.Key_Menu) win.undo()
        else if (fine.item && fine.item.held && fine.item.key(k)) return
        else if (k === Qt.Key_Tab || k === Qt.Key_Backtab) win.stepTab(k === Qt.Key_Tab ? 1 : -1)
        else if (k === Qt.Key_Escape) win.done()
        else if (k === Qt.Key_Up || k === Qt.Key_Down) { const dir = k === Qt.Key_Down ? 1 : -1; if (!(fine.item && fine.item.rowStep(dir))) win.stepQuestion(dir) }
        else if (k === Qt.Key_E) win.setAll(!win.all)
        else if (fine.item) fine.item.key(k)
        else if (k === Qt.Key_Left || k === Qt.Key_Right) win.walk(k === Qt.Key_Right ? 1 : -1)
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) win.pick(win.litIndex)
        else e.accepted = false
    }

    InputMask { window: win.window; shapes: win.place.behind || win.overlaid ? [{ x: 0, y: 0, width: win.width, height: win.height, radius: 0 }]
                                                                      : [{ x: deck.x, y: deck.y, width: deck.width, height: deck.height, radius: win.d(28) }] }
    BlurBehind {
        window: win.window
        shapes: (win.progress > 0.2 ? [{ x: deck.x, y: deck.y + slide.y, width: deck.width, height: deck.height, radius: win.d(28) }] : [])
            .concat(sample.shown && sample.glass.blurs ? [{ x: sample.x, y: sample.y, width: sample.width, height: sample.height, radius: sample.radius }] : [])
    }

    // ---- a window to look at, when none is open ----
    Item {
        id: sample
        readonly property bool shown: win.tab === "windows" && !Windows.hasWindow[win.screenName]
        readonly property real radius: win.d(16)
        readonly property alias glass: pane
        width: win.d(760); height: Math.min(win.d(430), win.floor - win.d(60))
        x: Math.round((win.width - width) / 2)
        y: Math.round((win.floor - height) / 2)
        opacity: shown ? win.progress : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Tokens.ms(260) } }
        Glass {
            id: pane
            anchors.fill: parent
            radius: sample.radius
            pal: win.pal
            material: Prefs.material(win.pal, "windows")
            live: LiveGlass.available
            screenSize: Qt.size(win.width, win.height)
            screenPos: Qt.point(sample.x, sample.y)
            fill: win.pal.surfaceLowest
            fillAlpha: 0.7
            rimA: win.pal.primary; rimB: win.pal.tertiary
            rimAlpha: 0.35
        }
        Text { x: win.d(26); y: win.d(20); text: "Home"; font.family: win.sans; font.pixelSize: win.d(17); font.weight: Font.DemiBold; color: win.ink }
        Text { anchors { right: parent.right; rightMargin: win.d(22) } y: win.d(18); text: "close"; font.family: Tokens.font.icons; font.pixelSize: win.d(20); color: win.ink2 }
        Column {
            x: win.d(26); y: win.d(76)
            spacing: win.d(20)
            Repeater { model: ["Home", "Downloads", "Pictures", "Videos", "Documents"]; Text { required property string modelData; text: modelData; font.family: win.sans; font.pixelSize: win.d(15); color: win.ink2 } }
        }
        Grid {
            x: win.d(210); y: win.d(76)
            columns: 4
            columnSpacing: win.d(44); rowSpacing: win.d(26)
            Repeater {
                model: ["Desktop", "Documents", "Downloads", "Games", "Music", "Pictures", "Projects", "Videos"]
                Column {
                    id: folder
                    required property string modelData
                    spacing: win.d(10)
                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: win.d(72); height: win.d(54); radius: win.d(9); color: win.pal.primary; opacity: 0.9 }
                    Text { width: win.d(92); horizontalAlignment: Text.AlignHCenter; text: folder.modelData; font.family: win.sans; font.pixelSize: win.d(14); color: win.ink }
                }
            }
        }
    }

    // ---- the deck ----
    Item {
        id: deck
        width: Math.min(win.d(1580), win.room.width - 2 * win.d(24))
        height: win.d(388)
        x: Math.round(win.room.x + (win.room.width - width) / 2)
        y: Math.round(win.room.y + win.room.height - height - win.d(win.barAt("bottom") > 0 ? 40 : 46))
        opacity: win.progress
        transform: Translate { id: slide; y: Math.round(win.d(36) * (1 - win.progress)) }
        Glass {
            anchors.fill: parent
            radius: win.d(28)
            fill: win.pal.surfaceLowest
            fillAlpha: win.pal.light ? 0.88 : 0.84
            rimA: win.ink; rimB: win.ink
            rimAlpha: 0.12
            sheen: 0.04
        }
        MouseArea { anchors.fill: parent; hoverEnabled: true }

        // the surfaces
        Row {
            x: win.d(36); y: win.d(30)
            height: win.d(42)
            spacing: win.d(30)
            Repeater {
                model: win.tabs
                Text {
                    id: tabName
                    required property var modelData
                    readonly property bool on: win.tab === modelData.id
                    Accessible.role: Accessible.PageTab
                    Accessible.name: modelData.name
                    Accessible.selected: on
                    Accessible.onPressAction: win.goTo(modelData.id)
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.name
                    font.family: win.display; font.pixelSize: win.d(22); font.variableAxes: ({ "wdth": 112, "wght": 600 })
                    color: on ? win.ink : C.alpha(win.ink, tabHover.hovered ? 0.88 : 0.7)
                    Behavior on color { ColorAnimation { duration: Tokens.ms(200) } }
                    HoverHandler { id: tabHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.goTo(tabName.modelData.id) }
                }
            }
        }

        component Chip: Rectangle {
            id: chip
            property string icon: ""
            property string text: ""
            property bool can: true
            property bool on: false
            property bool bright: false
            property bool still: false          // it says something, there's nothing to press
            property string name: chip.text
            signal pressed()
            Accessible.role: chip.still ? Accessible.StaticText : Accessible.Button
            Accessible.name: chip.name
            Accessible.selected: chip.on
            Accessible.onPressAction: if (chip.can && !chip.still) chip.pressed()
            height: win.d(42)
            width: chipRow.width + win.d(chip.text ? 34 : 24)
            radius: height / 2
            color: chip.bright ? win.lens : chip.on ? C.alpha(win.ink, 0.2) : chipHover.hovered && chip.can && !chip.still ? win.glass2 : chip.still ? "transparent" : win.glass1
            opacity: chip.can ? 1 : 0.4
            Behavior on color { ColorAnimation { duration: Tokens.ms(180) } }
            Row {
                id: chipRow
                anchors.centerIn: parent
                spacing: win.d(9)
                Text { visible: !!chip.icon; anchors.verticalCenter: parent.verticalCenter; text: chip.icon; font.family: Tokens.font.icons; font.pixelSize: win.d(19); color: chip.bright ? win.pal.surfaceLowest : win.ink }
                Text { visible: !!chip.text; anchors.verticalCenter: parent.verticalCenter; text: chip.text; font.family: win.sans; font.pixelSize: win.d(15.5); font.weight: Font.DemiBold; color: chip.bright ? win.pal.surfaceLowest : win.ink }
            }
            HoverHandler { id: chipHover; enabled: chip.can && !chip.still; cursorShape: Qt.PointingHandCursor }
            TapHandler { enabled: chip.can && !chip.still; onTapped: chip.pressed() }
        }
        Row {
            anchors { right: parent.right; rightMargin: win.d(36) }
            y: win.d(30)
            spacing: win.d(10)
            Chip { icon: "redo"; name: "Redo"; visible: looks.redos.length > 0; onPressed: win.redo() }
            Chip { icon: "undo"; text: "Undo"; can: !!win.pending || looks.steps.length > 0; onPressed: win.undo() }
            Rectangle {         // the two together: which it is, and the other
                visible: win.several && !win.everywhere
                width: scope.width + win.d(8); height: win.d(42); radius: height / 2
                color: win.glass1
                Row {
                    id: scope
                    x: win.d(4); y: win.d(4)
                    Chip { height: win.d(34); text: "This screen"; on: !win.all; color: on ? C.alpha(win.ink, 0.2) : "transparent"; onPressed: win.setAll(false) }
                    Chip { height: win.d(34); text: "Every screen"; on: win.all; color: on ? C.alpha(win.ink, 0.2) : "transparent"; onPressed: win.setAll(true) }
                }
            }
            Chip { visible: win.several && win.everywhere; icon: "desktop_windows"; text: "Every screen"; still: true }
            Chip { text: "Done"; bright: true; onPressed: win.done() }
        }

        // the questions
        Rectangle {
            x: win.d(24); y: list.y + list.pitch * Math.max(0, win.questions.findIndex(q => q.id === win.question))
            width: win.d(182); height: win.d(40); radius: win.d(13)
            color: win.glass2
            Behavior on y { NumberAnimation { duration: Tokens.ms(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
        }
        Column {
            id: list
            readonly property real pitch: win.d(44)
            x: win.d(24); y: win.d(100)
            spacing: win.d(4)
            Repeater {
                model: win.questions
                Item {
                    id: q
                    required property var modelData
                    readonly property bool on: win.question === modelData.id
                    Accessible.role: Accessible.PageTab
                    Accessible.name: modelData.name
                    Accessible.selected: on
                    Accessible.onPressAction: win.ask(modelData.id)
                    width: win.d(182); height: win.d(40)
                    Text {
                        x: win.d(14); anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - win.d(20)
                        elide: Text.ElideRight
                        text: q.modelData.name
                        font.family: win.sans; font.pixelSize: win.d(16.5); font.weight: Font.DemiBold
                        color: q.on || qHover.hovered ? win.ink : win.ink2
                    }
                    HoverHandler { id: qHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: win.ask(q.modelData.id) }
                }
            }
        }

        // the answers
        Item {
            id: stand
            readonly property real picW: win.d(190)
            readonly property real picH: win.d(150)
            readonly property real gap: win.d(16)
            readonly property int n: win.answers.length
            readonly property real back: stand.n <= 5 ? 0.86 : 0.76   // how big the ones that aren't lit are
            readonly property real full: stand.n < 1 ? 0 : (stand.n - 1) * (stand.picW * stand.back + stand.gap) + stand.picW + win.d(6)     // (and the lit one's ring)
            readonly property real over: Math.max(0, stand.full - stand.width)
            property real rolled: -1            // where the wheel left it (-1: on the lit one)
            x: win.d(232); y: win.d(98)
            width: parent.width - x - win.d(33); height: win.d(214)
            visible: win.question !== "fine"
            clip: stand.over > 0
            SwatchScene { id: scene; pal: win.pal; w: stand.picW; h: stand.picH }
            Row {
                id: row
                x: -(stand.rolled >= 0 ? stand.rolled : Math.max(0, Math.min(stand.over, win.litIndex * (stand.picW * stand.back + stand.gap) + stand.picW / 2 - stand.width / 2))) + win.d(3)
                Behavior on x { NumberAnimation { duration: Tokens.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
                y: win.d(4)
                height: parent.height
                spacing: stand.gap
                Repeater {
                    model: win.answers
                    Answer {
                        id: card
                        required property var modelData
                        deck: win
                        modelIndex: index
                        picW: stand.picW; picH: stand.picH
                        rest: stand.back
                        Loader {
                            anchors.fill: parent
                            sourceComponent: card.modelData.kind === "material" ? swatchC : card.modelData.kind === "look" ? lookC : sketchC
                        }
                        Component {
                            id: swatchC
                            Swatch {
                                scene: scene
                                radius: win.d(16)
                                area: win.part || "taskbar"
                                material: card.modelData.material
                                pal: card.modelData.mix ? mixed : win.pal
                                RicePalette {       // (its choices, not the screen's)
                                    id: mixed
                                    readonly property var mix: card.modelData.mix ? Prefs.mixes.find(m => m.id === card.modelData.mix) || null : null
                                    given: true
                                    values: mix ? Object.assign({}, win.pal.values, { _set: Prefs.mixOn(mix, win.part || "taskbar") }) : win.pal.values
                                }
                            }
                        }
                        Component { id: lookC; LookCard { studio: win; look: card.modelData.value; radius: win.d(16) } }
                        Component { id: sketchC; Sketch { pal: win.pal; kind: card.modelData.kind; value: card.modelData.value; radius: win.d(16) } }
                    }
                }
            }
            WheelHandler {
                enabled: stand.over > 0
                onWheel: e => { stand.rolled = Math.max(0, Math.min(stand.over, (stand.rolled >= 0 ? stand.rolled : -row.x) - (e.angleDelta.y || e.angleDelta.x))) }
            }
            Connections { target: win; function onLitIdChanged() { stand.rolled = -1 } }
            Text {
                visible: stand.n === 0
                width: Math.min(parent.width, win.d(620))
                wrapMode: Text.WordWrap
                y: win.d(66)
                text: win.emptyLine
                font.family: win.sans; font.pixelSize: win.d(17); color: win.ink2
            }
        }
        Loader {
            id: fine
            x: win.d(232); y: win.d(98)
            width: parent.width - x - win.d(36); height: win.d(222)
            active: win.question === "fine"
            sourceComponent: FineTune { deck: win }
        }

        // the line, and what the keys do
        Text {
            id: about
            y: parent.height - win.d(37) - height / 2
            x: win.d(232)
            width: hints.x - x - win.d(24)
            text: win.line
            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
            font.family: win.sans; font.pixelSize: win.d(15.5); color: win.ink2
        }
        Row {
            id: hints
            anchors { right: parent.right; rightMargin: win.d(36) }
            y: parent.height - win.d(37) - height / 2
            spacing: win.d(18)
            readonly property bool pad: win.input === "pad"
            Text {
                visible: win.input === "pointer"
                text: "What you pick stays."
                font.family: win.sans; font.pixelSize: win.d(14.5); color: win.ink2
            }
            Repeater {
                model: win.input === "pointer" ? [] : fine.item && fine.item.held ? fine.item.hints(hints.pad) : (hints.pad ? [["LB RB", "surface"], ["↕", "question"]] : [["Tab", "surface"], ["↑ ↓", "question"]])
                    .concat(fine.item ? fine.item.hints(hints.pad) : [[hints.pad ? "↔" : "← →", "try on"]], win.several && !win.everywhere ? [[hints.pad ? "Y" : "E", win.all ? "this screen" : "every screen"]] : [],
                            hints.pad ? [["X", "undo"], ["B", "keep and close"]] : [["Ctrl Z", "undo"], ["Esc", "keep and close"]])
                Row {
                    id: hint
                    required property var modelData
                    spacing: win.d(8)
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(height, glyph.implicitWidth + win.d(14)); height: win.d(26)
                        radius: hints.pad ? height / 2 : win.d(7)
                        color: hints.pad ? win.lens : win.glass2
                        Text { id: glyph; anchors.centerIn: parent; text: hint.modelData[0]; font.family: win.sans; font.pixelSize: win.d(12.5); font.weight: Font.Bold; color: hints.pad ? win.pal.surfaceLowest : win.ink }
                    }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: hint.modelData[1]; font.family: win.sans; font.pixelSize: win.d(14.5); color: win.ink2 }
                }
            }
        }
    }

    // ---- a name for a mix, a colour of your own ----
    readonly property Item namer: naming
    readonly property Item painter: colour
    NamingCard { id: naming; anchors.fill: parent; rice: win.pal; unit: win.k; onClosed: { focus = false; keys.forceActiveFocus() } }
    AccentEditor {
        id: colour
        anchors.fill: parent
        rice: win.pal
        unit: win.k
        model: QtObject {
            function setAccent(area, hex) { fine.item.set(area, "tint", hex) }
            function resetAccent(area) { fine.item.set(area, "tint", "auto") }
        }
        onClosed: { focus = false; keys.forceActiveFocus() }
    }

    // ---- tests: what it shows ----
    readonly property string state: JSON.stringify({ screen: win.screenName, tab: win.tab, question: win.question, answers: win.answers.map(a => a.id), lit: win.litId, used: win.usedId,
        stop: fine.item ? fine.item.stop : "", on: looks.target, input: win.input, line: win.line, open: win.wanted && win.progress >= 1, trying: Prefs.trying, sample: sample.shown,
        behind: (Shell.behind || Shell.under || { kind: "" }).kind, card: naming.open ? ["name", Math.round(naming.at.x), Math.round(naming.at.y)] : colour.item ? ["colour"] : [],
        deck: [deck.x, deck.y, deck.width, deck.height].map(Math.round), steps: looks.steps.length })
    onStateChanged: if (Shell.debug) sayState.restart()
    Timer { id: sayState; interval: 60; onTriggered: console.warn("ATOM look", win.state) }
}
