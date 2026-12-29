import QtQuick
import QtTest
import AtomGemini
import "../../modules/gemini/plasmoid/contents/ui"

// Gemini's signs while it works (modules/gemini): one clock of 25 steps a second behind all that moves, and few questions while T3 Code
// writes all the time (tests/test_gemini_rest.py runs it in a home of its own, where the program it starts only counts).
TestCase {
    id: t
    name: "GeminiRest"
    when: windowShown
    width: 200; height: 100
    Component { id: clockOf; WaveClock {} }
    Component { id: spy; SignalSpy {} }
    Component { id: starOf; GeminiStar { width: 20; height: 20 } }
    Component { id: activityOf; GeminiActivity {} }

    function test_clock_steps() {
        const c = createTemporaryObject(clockOf, t, { working: true })
        const s = createTemporaryObject(spy, t, { target: c, signalName: "tChanged" })
        wait(1000)
        verify(s.count >= 15 && s.count <= 27, s.count + " steps in a second")
        verify(c.energy > 0.8)
        c.working = false
        tryCompare(c, "energy", 0, 3500)        // (the waves die down, then nothing runs)
        compare(c.t, 0)
        s.clear(); wait(200)
        compare(s.count, 0)
    }
    function test_clock_rests_unseen() {
        const c = createTemporaryObject(clockOf, t, { working: true, seen: false })
        wait(200)
        compare(c.t, 0)
        c.seen = true; wait(300); verify(c.energy > 0)
        c.seen = false
        const at = c.t; wait(200); compare(c.t, at)
        c.working = false                       // (it ended out of sight: nothing is left of it)
        compare(c.energy, 0)
    }
    function test_star_is_still_at_rest() {
        const s = createTemporaryObject(starOf, t)
        fuzzyCompare(s.bobY, 0, 0.0001); fuzzyCompare(s.bobScale, 1, 0.0001)
        s.sway = 1; s.t = 1.45
        fuzzyCompare(s.bobY, -1.4, 0.001); fuzzyCompare(s.bobScale, 1.06, 0.001)
    }

    function asked() {                          // how often the program was started
        const x = new XMLHttpRequest(); x.open("GET", "file://" + act.homeDir + "/asked", false); x.send()
        return x.responseText.length
    }
    property var act: null
    Timer { id: writer; interval: 60; repeat: true; property int n: 0; onTriggered: { const x = new XMLHttpRequest(); x.open("PUT", "file://" + t.act.homeDir + "/.t3/userdata/statev2.sqlite-wal"); x.send("write " + n++) } }
    function test_few_questions() {
        act = createTemporaryObject(activityOf, t)
        if (!act.walWatch) skip("without Atom.Native nothing is watched")
        tryVerify(() => t.act.lastProbeMs > 0 && !t.act.probing)
        const before = asked()
        writer.start(); wait(6500); writer.stop()
        const busy = asked() - before
        verify(busy >= 2 && busy <= 5, busy + " in 6.5 s of writing")
        wait(1800)
        verify(act.lastProbeMs > act.wroteMs)   // (the last words were looked at)
        act.active = false
        const still = asked()
        writer.start(); wait(2000); writer.stop()
        compare(asked(), still)
        act.active = true
        tryVerify(() => t.asked() === still + 1, 2000)
    }
}
