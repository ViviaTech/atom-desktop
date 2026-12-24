pragma Singleton
import QtQuick
import Atom.Native
import Rice

// For whoever has a screen reader on (Orca): Atom's surfaces as it hears them. Controls say their own name, role and state
// (`Accessible` on each part), but two things Qt Quick keeps silent are done here, and only while a reader listens:
//   - a plain Text isn't in what a reader sees. A surface asks for its texts while it shows: Reader.watch(root), and
//     Reader.unwatch(root) as it goes. Texts inside a named control stay out (it speaks for them), glyphs too.
//   - Atom's own focus (the ring of panels/parts/Walker.qml, Control.qml, the launcher) isn't Qt's, so nothing is told when it
//     moves: Reader.stop(item) says the control it came to, Reader.place(item, words, before) where a surface with rows and
//     tabs of its own is now, Reader.say(item, words) anything else.
// tools/nested/test-reader.sh reads the desktop as Orca would.
QtObject {
    id: reader
    readonly property bool on: ScreenReader.active

    property var roots: []
    function watch(root) { if (root && roots.indexOf(root) < 0) roots = roots.concat([root]) }
    function unwatch(root) { if (roots.indexOf(root) >= 0) roots = roots.filter(r => r && r !== root) }
    // (again and again: a panel's rows come and go)
    property Timer again: Timer {
        interval: 700
        repeat: true
        triggeredOnStart: true
        running: reader.on && reader.roots.length > 0
        onTriggered: reader.read()
    }
    function read() {
        for (const root of roots) {
            if (!root) continue
            for (const t of ScreenReader.texts(root, Tokens.font.icons)) {
                t.Accessible.role = Accessible.StaticText
                t.Accessible.name = Qt.binding(() => reader.plain(t.text))
            }
            if (Shell.debug) for (const p of ScreenReader.presses(root)) reader.silent(p)
        }
    }
    function plain(s) { return String(s).replace(/<br\s*\/?>/gi, "\n").replace(/<[^>]+>/g, "").replace(/&nbsp;/g, " ").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&") }
    // tests: what can be pressed and has no name
    property var told: ({})
    function silent(p) { if (!told[p]) { told[p] = true; console.warn("ATOM reader silent", p) } }

    function say(item, words) {
        if (!on || !item || !words) return
        item.Accessible.announce(words, Accessible.Polite)
        if (Shell.debug) console.warn("ATOM reader says", JSON.stringify(words))
    }
    function bare(s) { return String(s).replace(/[.\s]+$/, "") }       // (what follows brings its own stop)
    // a place in words, from the widest to the narrowest (["Taskbar", "Material", "Glass", what it is]): says what's new since
    // `was` and what follows it. Gives back `now`, to be the next `was`
    function place(item, now, was) {
        const i = now.findIndex((w, n) => w !== (was || [])[n])
        if (i >= 0) say(item, now.slice(i).filter(w => w).map(reader.bare).join(". "))
        return now
    }
    function stop(item) { if (on && item) say(item, line(item)) }
    // "Wi-Fi, home network, switch, on"
    function line(item) {
        const a = item.Accessible, role = a.role
        const out = [a.name || String(item.stopLabel || ""), a.description]
        if (role === Accessible.CheckBox || role === Accessible.Switch) out.push("switch", a.checked ? "on" : "off")
        else if (role === Accessible.RadioButton) out.push("choice", a.checked ? "chosen" : "")
        else if (role === Accessible.Slider) out.push("slider", item.valueText || "")
        else if (role === Accessible.EditableText) out.push("text field")
        else if (role === Accessible.Button) out.push("button")
        return out.filter(w => w).map(reader.bare).join(", ")
    }
}
