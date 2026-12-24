import QtQuick
import QtTest
import Rice
import "../../qml/Atom/panels/parts"

// The control center's Level against a stand-in model that answers late, as PulseAudio and DDC monitors do
// (tests/test_control_levels.py runs it with qmltestrunner, offscreen). Real pointer drags, the wheel and the
// keys' steps.
Item {
    id: top
    width: 400; height: 300
    RicePalette { id: pal; given: true }

    // a model that applies each request `lag` ms later, in order (a drag sees it a few values behind)
    QtObject {
        id: model
        property real volume: 0.4
        property int lag: 120
        property var queue: []
        property var asked: []
        property bool deaf: false               // takes nothing (a device whose volume can't be set)
        function request(v) { asked.push(v); if (deaf) return; queue.push(v); if (!echo.running) echo.start() }
        function reset(v) { volume = v; queue = []; asked = []; deaf = false; echo.stop() }
    }
    Timer {
        id: echo; interval: model.lag; repeat: true
        onTriggered: { if (model.queue.length) model.volume = model.queue.shift(); if (!model.queue.length) stop() }
    }

    Level {
        id: lvl
        x: 20; y: 20; width: 360
        pal: pal
        label: "Output"
        value: model.volume
        settle: 400
        onMoved: v => model.request(v)
    }
    TestCase {
        name: "Level"
        when: windowShown

        function track() {
            // the track: the Rectangle anchored to the bottom (8 px high)
            for (const c of lvl.children) if (c.height === lvl.u(8) && c.radius === c.height / 2 && c.width > 100) return c
            return null
        }
        function at(t, f) { return t.mapToItem(lvl, f * t.width, t.height / 2) }
        function init() { lvl.core.held = false; lvl.settle = 400; lvl.throttle = 0; lvl.max = 1; lvl.floor = 0; lvl.writable = true; model.lag = 120; model.reset(0.4); wait(50) }

        function test_drag_ignores_late_answers() {
            const t = track(); verify(t)
            let p = at(t, 0.2)
            mousePress(lvl, p.x, p.y)
            for (const f of [0.3, 0.4, 0.5, 0.6, 0.7, 0.8]) {
                p = at(t, f); mouseMove(lvl, p.x, p.y); wait(30)
                // the model is behind (it answers 120 ms late): the knob stays with the pointer
                fuzzyCompare(lvl.shown, f, 0.02, "the knob follows the pointer at " + f + " (model at " + model.volume + ")")
                verify(lvl.holding)
            }
            mouseRelease(lvl, p.x, p.y)
            verify(model.volume < 0.75, "the model was still behind at release")
            fuzzyCompare(lvl.shown, 0.8, 0.02, "still the user's value right after release")
            wait(250)
            fuzzyCompare(lvl.shown, 0.8, 0.02, "late answers during the settle don't move it")
            tryVerify(() => !lvl.holding, 2000)
            fuzzyCompare(model.volume, 0.8, 0.02, "held until the model got there")
            fuzzyCompare(lvl.shown, 0.8, 0.02)
        }

        function test_shows_the_model_when_it_refuses() {
            model.reset(0.5); wait(400)
            model.deaf = true
            lvl.stepBy(1)
            fuzzyCompare(lvl.shown, 0.55, 0.001, "the step shows at once")
            tryVerify(() => !lvl.holding, 1500)
            fuzzyCompare(lvl.shown, 0.5, 0.001, "then the model's own value (it didn't take it)")
        }

        function test_follows_changes_made_elsewhere() {
            verify(!lvl.holding)
            model.volume = 0.25
            fuzzyCompare(lvl.shown, 0.25, 0.001, "a change from elsewhere shows at once")
            model.volume = 0.9
            fuzzyCompare(lvl.shown, 0.9, 0.001)
        }

        function test_throttle_spaces_reports_and_sends_the_last() {
            lvl.throttle = 150
            model.lag = 10
            const t = track()
            let p = at(t, 0.1)
            mousePress(lvl, p.x, p.y)
            for (let i = 2; i <= 9; i++) { p = at(t, i / 10); mouseMove(lvl, p.x, p.y); wait(15) }
            const during = model.asked.length
            verify(during <= 2, "few reports while dragging fast: " + JSON.stringify(model.asked))
            mouseRelease(lvl, p.x, p.y)
            fuzzyCompare(model.asked[model.asked.length - 1], 0.9, 0.02, "the last value goes out at release: " + JSON.stringify(model.asked))
            wait(400)
            fuzzyCompare(model.asked[model.asked.length - 1], 0.9, 0.02, "and nothing after it")
        }

        function test_steps() {
            model.lag = 5
            model.reset(0.63); wait(10)
            lvl.stepBy(1); wait(50)
            fuzzyCompare(model.volume, 0.65, 0.001, "up to the next step on the grid")
            lvl.stepBy(1); wait(50)
            fuzzyCompare(model.volume, 0.70, 0.001)
            lvl.stepBy(-1); wait(50)
            fuzzyCompare(model.volume, 0.65, 0.001)
            model.reset(0.98); wait(500)
            lvl.stepBy(1); wait(50)
            fuzzyCompare(model.volume, 1.0, 0.001, "never above max going up")
            lvl.stepBy(1); wait(50)
            compare(model.asked.length, 1, "at max, up does nothing")
        }

        function test_boosted_value_is_kept() {
            // a stream raised to 130 % elsewhere, a slider that tops out at 100 %
            model.lag = 5
            model.reset(1.3); wait(500)
            fuzzyCompare(lvl.range, 1.3, 0.001, "the slider reaches up to it")
            lvl.stepBy(1); wait(50)
            compare(model.asked.length, 0, "up never brings a boosted value down")
            lvl.stepBy(-1); wait(50)
            fuzzyCompare(model.volume, 1.25, 0.001, "down steps from where it is")
            // the wheel: a notch up does nothing either (it set 100 % before)
            model.reset(1.3); wait(500)
            const t = track(), p = at(t, 0.5)
            mouseWheel(lvl, p.x, p.y, 0, 120); wait(50)
            compare(model.asked.length, 0, "the wheel up keeps 130 %")
        }

        function test_range_frozen_while_held() {
            model.lag = 5
            model.reset(1.3); wait(500)
            const t = track()
            let p = at(t, 0.5)
            mousePress(lvl, p.x, p.y); wait(60)
            fuzzyCompare(model.volume, 0.65, 0.01, "half the track is half of 130 %")
            fuzzyCompare(lvl.range, 1.3, 0.001, "the range stays while held, though the value fell below 100 %")
            p = at(t, 0.75); mouseMove(lvl, p.x, p.y); wait(60)
            fuzzyCompare(model.volume, 0.975, 0.01, "the pointer keeps its mapping")
            mouseRelease(lvl, p.x, p.y)
            tryVerify(() => !lvl.holding, 1000)
            fuzzyCompare(lvl.range, 1.0, 0.001, "back to max once let go")
        }

        function test_wheel_touchpad_accumulates() {
            model.lag = 5
            model.reset(0.5); wait(500)
            const t = track(), p = at(t, 0.5)
            for (let i = 0; i < 3; i++) mouseWheel(lvl, p.x, p.y, 0, 30)
            wait(50)
            compare(model.asked.length, 0, "three small touchpad deltas are less than a notch")
            mouseWheel(lvl, p.x, p.y, 0, 30); wait(50)
            fuzzyCompare(model.volume, 0.55, 0.001, "a notch's worth makes one step")
        }

        function test_floor_and_readonly() {
            model.lag = 5
            lvl.floor = 0.01
            model.reset(0.04); wait(500)
            lvl.stepBy(-1); wait(50)
            fuzzyCompare(model.volume, 0.01, 0.001, "never below the floor")
            lvl.writable = false
            lvl.stepBy(1); wait(50)
            compare(model.asked.length, 1, "a read-only level doesn't step")
        }
    }
}
