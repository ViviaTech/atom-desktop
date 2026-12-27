pragma Singleton
import QtQuick
import Atom.Native
import Rice

// The first steps after an install: a card in the middle of the screen (panels/welcome/Panel.qml) with what a new login still
// brings and up to four things to try. Trying one leaves the card behind as a small "First steps" above the taskbar
// (WelcomePill), which brings it back, with a tick on what was tried, however it was reached. Done ends it for good.
// When it comes up by itself is atom/welcome.py's (after an install, and once at the next login; nothing runs here
// without its file). Atom Manager, the launcher's search and `atom welcome open` show it whenever it's wanted.
QtObject {
    id: wc
    property bool on: false                 // the card or the small one is there
    property string screen: ""
    property var tried: []
    property var left: []                   // what only a new login brings, in words
    property bool pad: false                // a controller is connected
    readonly property bool open: Shell.kind === "welcome"

    readonly property string drawer: { const r = Shell.drawerRoom(Array.from(Qt.application.screens).find(s => s.name === screen)); return ["top", "bottom", "left", "right"].find(e => r[e] > 0) || "" }     // the edge the app drawer is on
    readonly property var steps: [
        { id: "launcher", title: "Open the launcher", sub: "Your apps, games and search", glyph: "apps", key: "Meta" },
        drawer ? { id: "edge", title: "Touch the " + drawer + " edge", sub: "The app drawer: your open windows", glyph: ({ top: "keyboard_arrow_up", bottom: "keyboard_arrow_down", left: "keyboard_arrow_left", right: "keyboard_arrow_right" })[drawer], key: "" } : null,
        { id: "look", title: "Make it yours", sub: "Wallpaper, colours, every layer", glyph: "layers", key: "" },
        pad ? { id: "pad", title: "Use your controller", sub: "Everything here works with it", glyph: "sports_esports", key: "" } : null,
        { id: "control", title: "Open the Control Center", sub: "Sound, networks, quick switches", glyph: "tune", key: Hotkeys.text("control") },
    ].filter(s => !!s).slice(0, 4)
    readonly property int count: steps.filter(s => tried.indexOf(s.id) >= 0).length
    readonly property bool all: count === steps.length

    // ------------------------------------------------------------------ when
    readonly property string home: sh.home
    readonly property string rice: home + "/.config/plasma-rice/rice.py"
    readonly property string file: home + "/.local/state/rice/welcome.json"
    property bool started: false
    property bool asking: false
    function start() { if (!started) { started = true; read() } }
    property FileWatch watch: FileWatch { path: wc.started ? wc.file : ""; onChanged: wc.read() }      // (an install finishing in a running session)
    function read() {
        if (on || asking) return
        const x = new XMLHttpRequest()
        x.onreadystatechange = () => {
            if (x.readyState !== XMLHttpRequest.DONE) return
            let st = null
            try { st = JSON.parse(x.responseText || "null") } catch (e) {}
            if (!st || st.done || wc.on || wc.asking) return
            wc.asking = true
            sh.exec("welcome", [wc.rice, "welcome", "start", "--json"])
        }
        x.open("GET", "file://" + file)
        x.send()
    }
    property RiceShell sh: RiceShell {
        onNewData: (source, d) => {
            if (!/#welcome \d+$/.test(source)) return
            let got = null
            try { got = JSON.parse(d["stdout"] || "null") } catch (e) {}
            wc.asking = false
            if (!got) { console.warn("Atom: the first steps:", String(d["stderr"] || "").trim().split("\n").pop()); return }
            wc.left = got.left || []
            wc.pad = got.pad === true
            wc.tried = Array.from(new Set(wc.tried.concat(got.tried || [])))
            if (Shell.debug) console.warn("ATOM welcome", JSON.stringify(got))
            if (!got.show || wc.on) return
            wc.screen = wc.somewhere()
            wc.on = got.show === "small"
            if (got.show === "card") wc.calm.restart()
        }
    }
    function somewhere() { return Shell.home((Shell.bar && Shell.bar.pointer) || (Qt.application.screens[0] || {}).name) }
    // by itself: once the session has settled, and never over something else
    property Timer calm: Timer {
        interval: 3000
        repeat: true
        onTriggered: {
            const scr = wc.somewhere()
            if (wc.on || Shell.busy || Pad.locked || !scr || Windows.isFullscreen(scr)) return
            stop()
            wc.bring(scr, { hold: Date.now() + wc.hold })
        }
    }
    readonly property int hold: 12000       // it stays this long though another window takes the keyboard (SheetWindow)
    property bool looked: false             // the pointer is on the card
    property Timer fold: Timer {            // still without the keyboard after that: somebody is working, it goes small
        interval: 1000
        repeat: true
        running: wc.open && !!Shell.args && Number(Shell.args.hold) > 0
        onTriggered: if (Date.now() > Number(Shell.args.hold) && !wc.keyed && !wc.looked) Shell.close("welcome")
    }
    property bool keyed: false              // the card has the keyboard

    // asked for: Atom Manager, the search, `atom welcome open`
    function show(scr) {
        calm.stop()
        if (!asking) { asking = true; sh.exec("welcome", [rice, "welcome", "--json"]) }
        bring(scr || somewhere(), {})
    }
    function bring(scr, args) {
        screen = scr
        on = true
        const p = pill.objectAt(0)
        Shell.open("welcome", scr, p ? p.spot : null, args)
    }
    property Connections bus: Connections {
        target: Bus
        function onMessage(topic, data) { if (topic === "welcome" && data && data.op === "open") wc.show("") }
    }

    // ------------------------------------------------------------------ what was tried
    function did(id) {
        if (!on || tried.indexOf(id) >= 0 || !steps.some(s => s.id === id)) return
        tried = tried.concat([id])
        if (Shell.debug) console.warn("ATOM welcome tried", id, count, "of", steps.length)
        sh.exec("welcometried", [rice, "welcome", "tried", id])
    }
    property Connections kinds: Connections {
        target: Shell
        function onKindChanged() { if (Shell.kind === "control" || Shell.kind === "quick") wc.did("control"); else if (Shell.kind === "customize") wc.did("look") }
    }
    property Connections padInput: Connections { target: Gamepad; function onInUseChanged() { if (Gamepad.inUse) wc.did("pad") } }
    // a tile: the real thing opens, the card goes small meanwhile
    function go(id) {
        const scr = screen
        if (Shell.debug) console.warn("ATOM welcome go", id)
        if (id === "look") Shell.customize([], scr)
        else if (id === "edge") { Shell.close("welcome"); Shell.stripAsked(scr) }
        else if (id === "control") {
            const k = !Shell.island("control", scr) && Shell.island("quick", scr) ? "quick" : "control"
            Shell.open(k, scr, Shell.statusIsland(scr))
        } else
            Shell.open("launcher", scr, Shell.island("launcher", scr), { input: id === "pad" ? "pad" : "pointer" })
    }
    function logOut() { Shell.open("power", screen, null, { pick: "logout" }) }
    function keys() {
        Shell.settings("atom_keys")
    }
    function finish() {
        on = false
        calm.stop()
        Shell.close("welcome")
        if (Shell.debug) console.warn("ATOM welcome done")
        sh.exec("welcomedone", [rice, "welcome", "done"])
    }
    property Timer over: Timer {            // all of it tried and nothing left: it says so, then it goes
        interval: 9000
        running: wc.on && wc.all && !wc.left.length && !Shell.busy
        onTriggered: wc.finish()
    }

    readonly property var screenObj: {
        const all = Array.prototype.slice.call(Qt.application.screens)
        return all.find(s => s.name === wc.screen) ?? all[0] ?? null
    }
    property Instantiator pill: Instantiator {
        model: wc.on && wc.screenObj && !Shell.quitting ? [wc.screenObj] : []
        delegate: WelcomePill {
            required property var modelData
            screenObj: modelData
        }
    }
}
