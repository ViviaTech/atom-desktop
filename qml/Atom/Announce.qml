pragma Singleton
import QtQuick
import Atom.Native
import Rice
import "announce.js" as Say

// What just changed, said for a moment on the screen it's about: the volume, the brightness, the touchpad ... (AnnouncePlate draws it).
// KDE's programs tell plasmashell (org.kde.osdService); Atom.Native's Osd has those calls come here, and what Atom doesn't know (announce.js)
// is still KDE's to show. Off on the Customize page is KDE's own switch for these, so nothing shows then.
QtObject {
    id: a
    property var now: null                      // announce.js level() or words(): what it shows (kept while it goes)
    property string screen: ""                  // where
    property bool up: false
    property int count: 0                       // how often something was said
    readonly property bool inPage: Shell.kind === "customize" && Shell.screen === screen           // that page covers the screen, and draws it
    readonly property string place: Prefs.get("osd.place")
    readonly property bool number: Prefs.get("osd.number")
    readonly property bool on: (Tokens.chosen.value || {})["osd.on"] !== false

    property bool started: false
    function start() { a.started = true; Osd.knows = Object.keys(Say.KNOWN).concat(["hide"]) }
    property Binding taken: Binding { target: Osd; property: "active"; value: a.started }

    function screens() { return Array.prototype.slice.call(Qt.application.screens) }
    function screenOf(rect) {
        const s = rect && rect.width > 0 ? a.screens().find(s => Math.abs(s.virtualX - rect.x) < 2 && Math.abs(s.virtualY - rect.y) < 2) : null
        return s ? s.name : Shell.home((a.screens()[0] || {}).name)
    }
    function say(n, screenName) {
        if (!n || !a.on || (n.value < 0 && !n.text)) return
        a.now = n
        a.screen = screenName || a.screenOf(n.at)
        a.up = true
        a.count++
        gone.interval = Say.stay(n)
        gone.restart()
        Osd.said(n.kde, n.value < 0 ? -1 : Math.round(n.value), n.most, n.value < 0 ? n.text : n.name)
        if (Shell.debug) console.warn("ATOM announce", a.screen, n.icon, n.value, n.name || n.text)
    }
    // as it looks now, on the screen that's being changed (the Customize page)
    function show(screenName) { a.say(Say.KNOWN.volumeChanged(55, 100), screenName) }
    property Timer gone: Timer { onTriggered: a.up = false }
    property Connections heard: Connections {
        target: Osd
        function onAsked(what, values) {
            if (what === "hide") { a.up = false; return }
            a.say(Say.of(what, Array.from(values), a.screens().length > 1), "")
        }
    }
    // a change of where it stands shows at once
    property Connections changed: Connections {
        target: a
        enabled: Shell.kind === "customize"
        function onPlaceChanged() { a.show(Shell.screen) }
        function onNumberChanged() { a.show(Shell.screen) }
    }
}
