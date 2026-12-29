import QtQuick
import QtTest
import Rice

// One screen's colours for everything on it (qml/Rice/PaletteHub.qml, PaletteScreen.qml, RicePalette.qml; tests/test_palette_hub.py runs
// it in a home of its own, with palette-A.json red and palette-B.json blue). `write` changes a file as rice.py does.
TestCase {
    id: t
    name: "PaletteHub"
    when: windowShown
    width: 100; height: 100

    Component { id: made; RicePalette {} }
    Component {
        id: slotted
        Item {
            property bool atomBarSlot: true
            property bool seen: false
            property alias pal: p
            Item { RicePalette { id: p; output: "A" } }
        }
    }
    Component { id: steps; SignalSpy {} }
    Component {         // (what asks for its output and its values at once, before either is there: Prefs.material(pal, part) does)
        id: asking
        Item { property string screenName: "A"; property string says: p.output + p.values.primary; RicePalette { id: p; output: parent.screenName } }
    }

    function pal(props) {
        const p = createTemporaryObject(made, t, props)
        tryVerify(() => p.given || p.glide)
        return p
    }
    // a wallpaper's new colours on a screen, as if its file had changed
    function wear(output, primary) { PaletteHub.made[output].take(JSON.stringify({ primary: primary, muted: "#808080", on_surface: "#ffffff", red: "#ff0000" })) }
    function near(a, b) { return Math.abs(a.r - b.r) < 0.02 && Math.abs(a.g - b.g) < 0.02 && Math.abs(a.b - b.b) < 0.02 }
    function between(p) { return !near(p.primary, Qt.color("#ff0000")) && !near(p.primary, Qt.color("#00ff00")) }

    function test_shared_by_a_screen() {
        wearAll()
        const a = pal({ output: "A" }), n = a.src.users, b = pal({ output: "A" }), c = pal({ output: "B" })
        compare(a.src, b.src)
        verify(a.src !== c.src)
        compare(a.src.users, n + 1)
        verify(a.values === b.values)
        compare(a.primary, Qt.color("#ff0000"))
        compare(c.primary, Qt.color("#0000ff"))
        wear("A", "#00ff00")
        tryVerify(() => t.between(a))
        compare(a.primary, b.primary)               // (at the same point of one fade)
        compare(c.primary, Qt.color("#0000ff"))     // (another screen's is its own)
        tryCompare(a, "primary", Qt.color("#00ff00"), 2000)
        compare(b.primary, a.primary)
        compare(a.red, b.red)
    }
    function wearAll() { const a = pal({ output: "A" }), b = pal({ output: "B" }); wear("A", "#ff0000"); wear("B", "#0000ff"); tryCompare(a, "primary", Qt.color("#ff0000"), 2000); tryCompare(b, "primary", Qt.color("#0000ff"), 2000); wait(150) }

    // what can't be seen has no part in a fade: one step when it's over
    function test_hidden_takes_one_step() {
        wearAll()
        const seen = pal({ output: "A" }), hidden = pal({ output: "A", live: false })
        const s = createTemporaryObject(steps, t, { target: hidden, signalName: "primaryChanged" }), l = createTemporaryObject(steps, t, { target: seen, signalName: "primaryChanged" })
        wear("A", "#00ff00")
        tryCompare(seen, "primary", Qt.color("#00ff00"), 2000)
        tryCompare(hidden, "primary", Qt.color("#00ff00"), 2000)
        compare(s.count, 1)
        verify(l.count > 3, l.count + " steps in sight")
        // (coming into sight afterwards changes nothing)
        hidden.live = true
        compare(s.count, 1)
    }
    // coming into sight in the middle of a fade: where the others are, and never back
    function test_joins_mid_fade() {
        wearAll()
        const seen = pal({ output: "A" }), late = pal({ output: "A", live: false })
        wear("A", "#00ff00")
        tryVerify(() => t.between(seen))
        compare(late.primary, Qt.color("#ff0000"))
        late.live = true
        compare(late.primary, seen.primary)
        let last = late.primary.g
        for (let i = 0; i < 12; i++) { wait(40); verify(late.primary.g >= last - 0.001); compare(late.primary, seen.primary); last = late.primary.g }
        tryCompare(late, "primary", Qt.color("#00ff00"), 2000)
    }
    function test_asked_as_it_is_made() {
        wearAll()
        compare(createTemporaryObject(asking, t).says, "A#ff0000")
    }
    // on a bar its slot says whether it can be seen
    function test_a_bars_slot_says() {
        wearAll()
        const at = createTemporaryObject(slotted, t)
        tryVerify(() => at.pal.glide)
        compare(at.pal.live, false)
        at.seen = true
        compare(at.pal.live, true)
        compare(pal({ output: "A" }).live, true)
    }
    // the ground it stands on is a palette's own
    function test_ground_is_its_own() {
        wearAll()
        const a = pal({ output: "A" }), b = pal({ output: "A", ground: Qt.color("#808080") })
        compare(a.muted, Qt.color("#808080"))
        verify(b.muted !== a.muted)
        compare(a.src, b.src)
        verify(a.inkOn(a.muted, 4.5, Qt.color("#808080")) !== a.muted)
    }
    // given: no screen, colours and a fade of its own
    function test_given_is_apart() {
        const n = Object.keys(PaletteHub.made).length
        const g = pal({ given: true, output: "nowhere", values: { primary: "#ff0000" } })
        compare(g.src, null)
        compare(Object.keys(PaletteHub.made).length, n)
        compare(g.primary, Qt.color("#ff0000"))
        tryVerify(() => g.glide)
        g.values = { primary: "#00ff00" }
        tryVerify(() => t.between(g))
        tryCompare(g, "primary", Qt.color("#00ff00"), 2000)
    }
    // to another screen: a glide, and never through colours that aren't there yet
    function test_to_another_screen() {
        wearAll()
        const p = pal({ output: "A" })
        p.output = "B"
        verify(p.primary.r > 0.9)
        tryVerify(() => p.primary.r > 0.1 && p.primary.r < 0.9)
        tryCompare(p, "primary", Qt.color("#0000ff"), 2000)
        p.output = "C"                              // (palette-C.json hasn't been read yet)
        compare(p.primary, Qt.color("#0000ff"))
        verify(p.loaded)
        tryCompare(p, "primary", Qt.color("#00ffff"), 3000)
    }
    // a screen nobody reads is dropped; one that's read again in time isn't
    function test_gone_with_its_last() {
        const p = made.createObject(t, { output: "C" }), was = p.src
        tryVerify(() => p.loaded)
        p.destroy()
        tryCompare(was, "users", 0)
        const again = made.createObject(t, { output: "C" })
        compare(again.src, was)
        wait(3300)
        verify("C" in PaletteHub.made)
        again.destroy()
        tryVerify(() => !("C" in PaletteHub.made), 5000)
    }
    // a file that's replaced is read once, however many read it
    function test_the_file() {
        if (!WatchSupport.make(t)) skip("without Atom.Native only a file that's replaced is seen")
        const p = pal({ output: "F" }), q = pal({ output: "F" })
        const s = createTemporaryObject(steps, t, { target: p.src.pal, signalName: "valuesChanged" })
        const x = new XMLHttpRequest()
        x.open("PUT", "file://" + p.src.folder + "palette-F.json")
        x.send(JSON.stringify({ primary: "#00ff00" }))
        tryCompare(q, "primary", Qt.color("#00ff00"), 4000)
        compare(p.primary, q.primary)
        compare(s.count, 1)
    }
    // hidden light-theme colours match live ones (tuned() reads values._scheme directly)
    function test_hidden_light_theme_matches_live() {
        wearAll()
        const seen = pal({ output: "A" }), hidden = pal({ output: "A", live: false })
        PaletteHub.made["A"].take(JSON.stringify({ _scheme: "light", primary: "#2255cc", muted: "#808080", on_surface: "#111111", red: "#ff6688" }))
        tryCompare(seen, "primary", Qt.color("#2255cc"), 2000)
        tryCompare(hidden, "primary", Qt.color("#2255cc"), 2000)
        compare(hidden.red, seen.red)
    }
}
