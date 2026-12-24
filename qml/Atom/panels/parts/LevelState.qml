import QtQuick

// What a level of the control center does, without its look (Level.qml: a row; Pillar.qml: a tall one; both can show the
// same state).
//
// `value` is the model's (1 = 100 %). It may sit above `max` (a stream raised elsewhere): the slider then reaches
// up to it and the 100 % mark shows, and stepping up never brings it down. It reports `moved(v)`:
//   - while it is held (dragged, or stepped by the wheel or the keys) and for `settle` ms after (longer while the
//     model is still catching up, up to `settleMax`), it shows what was set and ignores the model, so a model that
//     answers late (PulseAudio's echoes, a slow DDC monitor) never pulls the knob back mid-drag; then it follows
//     the model again (a change made elsewhere shows at once);
//   - `throttle` (ms) spaces the reports (a DDC monitor takes ~50 ms a write); the last one always goes out at
//     release;
//   - its range is frozen while held, so the knob stays under the pointer.
Item {
    id: st
    visible: false
    property real value: 0
    property real max: 1                    // the slider's top (1.5: volume may go above 100 %)
    property real step: 0.05                // the wheel's and the keys' step
    property real floor: 0                  // the lowest it sets (a screen never goes black)
    property int throttle: 0
    property int settle: 450
    property bool writable: true
    signal began()                          // a hold starts (a drag, a step): before its first move
    signal moved(real v)

    property bool held: false               // the user's value shows, not the model's
    property real pos: 0                    // that value
    property real heldRange: 1
    readonly property real shown: held ? pos : value
    readonly property real range: held ? heldRange : Math.max(max, value)
    readonly property real frac: range > 0 ? Math.max(0, Math.min(1, shown / range)) : 0
    property real pending: -1
    property real wheelAcc: 0

    function hold() {
        if (!held) { heldRange = Math.max(max, value); pos = value; held = true; st.began() }
        settleTimer.stop()
        waited = 0
    }
    function letGo() { waited = 0; settleTimer.restart() }
    // let go once the model has caught up with what was set: while its answers are still coming in (a backlog would
    // walk the knob through them) it waits, up to `settleMax`; a model standing still elsewhere (it didn't take the
    // value, or something else set it) shows at once
    property int settleMax: 2500
    property int waited: 0
    property double valueAt: 0
    onValueChanged: valueAt = Date.now()
    Timer {
        id: settleTimer
        interval: st.settle
        onTriggered: {
            st.waited += interval
            const behind = Math.abs(st.value - st.pos) > 0.004, moving = Date.now() - st.valueAt < 300
            if (behind && moving && st.waited < st.settleMax) { interval = 120; restart(); return }
            interval = Qt.binding(() => st.settle)
            st.held = false
        }
    }

    // set from the slider: shows now, reports now or at the throttle's next beat
    function send(v) {
        pos = v
        if (st.throttle <= 0) { st.moved(v); return }
        pending = v
        if (!gate.running) { flush(); gate.restart() }
    }
    function flush() { if (pending >= 0) { const v = pending; pending = -1; st.moved(v) } }
    Timer { id: gate; interval: Math.max(1, st.throttle); onTriggered: if (st.pending >= 0) { st.flush(); restart() } }

    function clampV(v) { return Math.max(floor, Math.min(heldRange, v)) }
    // one step up or down (keys, the wheel): to the next step on the grid, never above `max` going up (and never
    // down from a value already above it), never below `floor`
    function stepBy(dir) {
        if (!writable || dir === 0) return
        hold()
        const s = step > 0 ? step : 0.05, base = shown
        let v
        if (dir > 0) {
            if (base >= max - 1e-6) { letGo(); return }
            v = Math.min(max, (Math.floor(base / s + 1e-6) + 1) * s)
        } else {
            v = Math.max(floor, (Math.ceil(base / s - 1e-6) - 1) * s)
        }
        v = Math.round(v * 10000) / 10000
        if (Math.abs(v - base) > 1e-6) { send(v); flush() }
        letGo()
    }
    // a notch is 120; a touchpad sends many small ones: a step per notch's worth
    function wheel(w) {
        wheelAcc += w.angleDelta.y !== 0 ? w.angleDelta.y : -w.angleDelta.x
        while (Math.abs(wheelAcc) >= 120) {
            const d = wheelAcc > 0 ? 1 : -1
            wheelAcc -= d * 120
            stepBy(d)
        }
    }
}
