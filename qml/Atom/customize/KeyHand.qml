import QtQuick

// Moving a thing with the keys: hold Enter on it and it's in hand, the arrows move it (with Shift: finer), Enter leaves it there and Esc puts
// it back. With a controller: X (the Menu key), then the same. What can be moved is a stop with `grips` and grip(), which hands it to the Carry.
Item {
    id: hand
    required property var walk                  // panels/parts/Walker.qml
    required property Carry carry
    property Item on: null                      // what Enter is held on: let go early, it's pressed instead
    readonly property var arrows: ({ [Qt.Key_Left]: [-1, 0], [Qt.Key_Right]: [1, 0], [Qt.Key_Up]: [0, -1], [Qt.Key_Down]: [0, 1] })
    readonly property var keys: carry.stepping ? [["↑ ↓ ← →", "Move it"], ["Enter", "Leave it there"], ["Esc", "Put it back"]] : null
    readonly property var buttons: carry.stepping ? [["✥", "Move it"], ["A", "Leave it there"], ["B", "Put it back"]] : null
    function enter(k) { return k === Qt.Key_Return || k === Qt.Key_Enter }

    // -> true: it was for this
    function press(event) {
        const k = event.key
        if (carry.stepping) {
            const by = hand.arrows[k]
            if (by) carry.step(by[0], by[1], !!(event.modifiers & Qt.ShiftModifier))
            else if (hand.enter(k) && !event.isAutoRepeat) carry.put()
            else if (k === Qt.Key_Escape) carry.cancel()
            return true
        }
        const f = walk.keyed ? walk.focusItem : null
        if (k === Qt.Key_Menu && f && f.grips === true) { f.grip(); return true }
        if (!hand.enter(k)) return false
        if (event.isAutoRepeat) return true     // (held on anything else, it's still pressed once)
        if (!f || f.grips !== true) return false
        hand.on = f
        held.restart()
        return true
    }
    function release(event) {
        if (!hand.enter(event.key) || event.isAutoRepeat || !hand.on) return false
        const f = hand.on
        hand.on = null
        if (held.running) { held.stop(); if (f === walk.focusItem) walk.press(Qt.Key_Return) }
        return true
    }
    Timer { id: held; interval: 380; onTriggered: if (hand.on && hand.on === hand.walk.focusItem) hand.on.grip() }
}
