import QtQuick
import QtTest
import Rice
import "../../qml/Atom/panels/parts"

// What a copy that reports all the time redraws (qml/Atom/panels/parts/JobLines.qml): four times a second at most, but for what matters.
TestCase {
    id: t
    name: "JobLines"
    when: windowShown
    width: 400; height: 200
    RicePalette { id: pal; given: true }
    Component { id: made; JobLines { width: 380; pal: pal } }
    Component { id: spy; SignalSpy {} }
    function lines() { const j = createTemporaryObject(made, t, { says: { name: "a.iso", to: "to Backup", sub: "0 of 9 GB" } }); wait(300); return j }

    function test_steady_copy() {
        const j = lines(), s = createTemporaryObject(spy, t, { target: j, signalName: "reachedChanged" })
        for (let i = 1; i <= 50; i++) { j.percent = 10 + i / 5; j.says = { name: "a.iso", to: "to Backup", sub: i + " of 50" }; wait(20) }
        verify(s.count >= 3 && s.count <= 8, s.count + " renewals in a second")
        verify(!j.leaps)
        tryCompare(j, "reached", 20, 600)           // (the last word of it is never lost)
        compare(j.shown.sub, "50 of 50")
    }
    function test_at_once() {
        const j = lines()
        j.percent = 40; wait(5); j.percent = 41; wait(5)
        compare(j.reached, 40)
        j.paused = true; j.says = { name: "a.iso", to: "", sub: "Paused" }
        tryVerify(() => j.shown.sub === "Paused" && j.reached === 41, 100)
        j.paused = false; j.percent = 100
        tryCompare(j, "reached", 100, 100)
        verify(j.leaps)                             // (a big step glides)
        j.over = true; j.failed = true; j.says = { name: "a.iso", to: "", sub: "No room" }
        tryVerify(() => j.shown.sub === "No room", 100)
    }
}
