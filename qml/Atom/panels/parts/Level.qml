import QtQuick
import org.kde.kirigami as Kirigami
import Rice

// A level of the control center (a volume, a screen's brightness, a light): an icon that can be a button (mute),
// a name with a word after it, the value, and a smooth slider; with `more`, a chevron (a group's own rows).
//
// `value` is the model's (1 = 100 %). It may sit above `max` (a stream raised elsewhere): the slider then reaches
// up to it and the 100 % mark shows, and stepping up never brings it down. The slider reports `moved(v)`:
//   - while it is held (dragged, or stepped by the wheel or the keys) and for `settle` ms after (longer while the
//     model is still catching up, up to `settleMax`), it shows what was set and ignores the model, so a model that
//     answers late (PulseAudio's echoes, a slow DDC monitor) never pulls the knob back mid-drag; then it follows
//     the model again (a change made elsewhere shows at once);
//   - `throttle` (ms) spaces the reports (a DDC monitor takes ~50 ms a write); the last one always goes out at
//     release;
//   - its range is frozen while held, so the knob stays under the pointer.
// Keys come from the panel (it owns the focus): stepBy(+1 / -1), and the icon's action (iconClicked).
Item {
    id: lvl
    required property RicePalette pal
    property real ui: 1
    property string icon: ""                // a Material Symbols glyph
    property string iconSource: ""          // or an app's icon (muted: it fades and wears a small badge)
    property string label: ""
    property string sub: ""                 // a word after the name, dimmer (what plays, "paused"...)
    property real value: 0
    property real max: 1                    // the slider's top (1.5: volume may go above 100 %)
    property real step: 0.05                // the wheel's and the keys' step
    property real floor: 0                  // the lowest it sets (a screen never goes black)
    property int throttle: 0
    property int settle: 450
    property bool dim: false                // muted / off: the fill goes grey
    property bool writable: true            // false: the value only shows (no knob, no drag)
    property bool more: false
    property bool expanded: false           // with `more`: the chevron points up while its rows show
    property bool compact: false            // an app's row: a little smaller
    property bool iconActs: true            // the icon is a button (mute, on/off)
    property bool focused: false            // the panel's key focus is here
    property string valueText: Math.round(shown * 100) + "%"
    property color tint: pal.primary
    readonly property bool focusStop: visible && opacity > 0.5     // (the panel walks these with the keys)
    readonly property string stopKind: "level"
    signal began()                          // a hold starts (a drag, a step): before its first move
    signal moved(real v)
    signal iconClicked()
    signal opened()
    function u(n) { return Math.round(n * ui) }
    implicitHeight: u(compact ? 40 : 44)

    // ------------------------------------------------------------------ the state
    property bool held: false               // the user's value shows, not the model's
    property real pos: 0                    // that value
    property real heldRange: 1
    readonly property bool holding: held
    readonly property real shown: held ? pos : value
    readonly property real range: held ? heldRange : Math.max(max, value)
    readonly property real frac: range > 0 ? Math.max(0, Math.min(1, shown / range)) : 0
    property real pending: -1
    property real wheelAcc: 0

    function hold() {
        if (!held) { heldRange = Math.max(max, value); pos = value; held = true; lvl.began() }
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
        interval: lvl.settle
        onTriggered: {
            lvl.waited += interval
            const behind = Math.abs(lvl.value - lvl.pos) > 0.004, moving = Date.now() - lvl.valueAt < 300
            if (behind && moving && lvl.waited < lvl.settleMax) { interval = 120; restart(); return }
            interval = Qt.binding(() => lvl.settle)
            lvl.held = false
        }
    }

    // set from the slider: shows now, reports now or at the throttle's next beat
    function send(v) {
        pos = v
        if (lvl.throttle <= 0) { lvl.moved(v); return }
        pending = v
        if (!gate.running) { flush(); gate.restart() }
    }
    function flush() { if (pending >= 0) { const v = pending; pending = -1; lvl.moved(v) } }
    Timer { id: gate; interval: Math.max(1, lvl.throttle); onTriggered: if (lvl.pending >= 0) { lvl.flush(); restart() } }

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
    function activate() { if (lvl.iconActs) lvl.iconClicked() }
    function menu() { if (lvl.more) lvl.opened() }

    Accessible.role: Accessible.Slider
    Accessible.name: lvl.label

    // ------------------------------------------------------------------ the look
    Rectangle {     // the icon (a button)
        id: btn
        anchors.verticalCenter: parent.verticalCenter
        width: lvl.u(lvl.compact ? 32 : 36); height: width; radius: width / 2
        color: im.containsMouse && lvl.iconActs ? C.alpha(lvl.pal.fg, 0.12) : C.alpha(lvl.pal.fg, appIcon.visible ? 0.04 : 0.06)
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
        Text {
            anchors.centerIn: parent
            visible: !appIcon.visible
            text: lvl.icon
            color: lvl.dim ? lvl.pal.muted : lvl.pal.fg
            font.family: Tokens.font.icons
            font.pixelSize: lvl.u(lvl.compact ? 17 : 19)
        }
        Kirigami.Icon {         // (an app without an icon in the theme keeps the glyph: `valid` stays true then, the status says)
            id: appIcon
            anchors.centerIn: parent
            visible: !!lvl.iconSource && status !== Kirigami.Icon.Error
            width: lvl.u(lvl.compact ? 20 : 22); height: width
            source: lvl.iconSource
            fallback: ""
            opacity: lvl.dim ? 0.4 : 1
            Behavior on opacity { NumberAnimation { duration: Tokens.base } }
        }
        Rectangle {     // muted, on an app's icon
            visible: appIcon.visible && lvl.dim
            anchors { right: parent.right; bottom: parent.bottom; margins: -lvl.u(2) }
            width: lvl.u(15); height: width; radius: width / 2
            color: lvl.pal.surface
            border.width: 1
            border.color: C.alpha(lvl.pal.edge, Tokens.alpha.outline)
            Text { anchors.centerIn: parent; text: "volume_off"; color: lvl.pal.fgDim; font.family: Tokens.font.icons; font.pixelSize: lvl.u(10) }
        }
        MouseArea { id: im; anchors.fill: parent; enabled: lvl.iconActs; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: lvl.iconClicked() }
    }
    Row {
        id: words
        anchors { left: btn.right; leftMargin: lvl.u(12); top: parent.top; topMargin: lvl.u(lvl.compact ? 1 : 2) }
        width: track.width - pct.implicitWidth - lvl.u(8)
        spacing: lvl.u(6)
        clip: true
        Text {
            id: name
            width: Math.min(implicitWidth, words.width - (lvl.sub ? Math.min(Math.ceil(subW.advanceWidth), words.width * 0.55) + words.spacing : 0))
            text: lvl.label
            elide: Text.ElideRight
            color: lvl.pal.fgDim
            font.family: Tokens.font.ui
            font.weight: Font.Medium
            font.pixelSize: lvl.u(11)
        }
        // (its natural width: the Text's own implicitWidth moves with the width it's given here, a binding loop)
        TextMetrics { id: subW; font: subT.font; text: lvl.sub }
        Text {
            id: subT
            visible: lvl.sub !== ""
            width: Math.max(0, words.width - name.width - words.spacing)
            text: lvl.sub
            elide: Text.ElideRight
            color: lvl.pal.muted
            font.family: Tokens.font.ui
            font.pixelSize: lvl.u(11)
        }
    }
    Text {
        id: pct
        anchors { right: track.right; top: parent.top; topMargin: lvl.u(lvl.compact ? 1 : 2) }
        text: lvl.valueText
        // above 100 %: the value says so (no colour of its own beyond the palette's warning)
        color: lvl.shown > 1.005 && !lvl.dim ? lvl.pal.warn : lvl.pal.muted
        font.family: Tokens.font.ui
        font.features: { "tnum": 1 }
        font.pixelSize: lvl.u(11)
    }
    Rectangle {
        id: track
        anchors { left: btn.right; leftMargin: lvl.u(12); right: chev.left; rightMargin: lvl.more ? lvl.u(6) : 0; bottom: parent.bottom; bottomMargin: lvl.u(lvl.compact ? 7 : 8) }
        height: lvl.u(lvl.compact ? 6 : 8)
        radius: height / 2
        color: C.alpha(lvl.pal.fg, 0.1)
        Rectangle {
            id: fill
            width: Math.max(parent.height, parent.width * lvl.frac)
            height: parent.height
            radius: height / 2
            opacity: lvl.writable ? 1 : 0.6
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: lvl.dim ? C.alpha(lvl.pal.fg, 0.25) : lvl.tint }
                GradientStop { position: 1; color: lvl.dim ? C.alpha(lvl.pal.fg, 0.35) : lvl.pal.tertiary }
            }
            Behavior on width { enabled: !drag.pressed; NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
        }
        Rectangle {     // 100 %, when the slider reaches above it
            visible: lvl.range > 1.01
            x: Math.round(parent.width / lvl.range) - width / 2
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(1, lvl.u(2)); height: parent.height + lvl.u(6); radius: width / 2
            color: C.alpha(lvl.pal.fg, 0.35)
        }
        Rectangle {     // the knob
            visible: lvl.writable
            x: Math.max(0, Math.min(parent.width - width, parent.width * lvl.frac - width / 2))
            anchors.verticalCenter: parent.verticalCenter
            width: lvl.u(drag.pressed || drag.containsMouse || lvl.focused ? 18 : 14); height: width; radius: width / 2
            color: "white"
            border.width: 1
            border.color: C.alpha(lvl.pal.edge, 0.3)
            Behavior on width { NumberAnimation { duration: Tokens.fast } }
            Behavior on x { enabled: !drag.pressed; NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
        }
        MouseArea {
            id: drag
            anchors.fill: parent
            anchors.margins: -lvl.u(10)
            enabled: lvl.writable
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            preventStealing: true
            function at(mx) { return lvl.clampV((mx - lvl.u(10)) / track.width * lvl.heldRange) }
            onPressed: mouse => { lvl.hold(); lvl.send(at(mouse.x)) }
            onPositionChanged: mouse => { if (pressed) lvl.send(at(mouse.x)) }
            onReleased: { lvl.flush(); lvl.letGo() }
            onCanceled: { lvl.flush(); lvl.letGo() }
            onWheel: wheel => {
                // a notch is 120; a touchpad sends many small ones: a step per notch's worth
                lvl.wheelAcc += wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : -wheel.angleDelta.x
                while (Math.abs(lvl.wheelAcc) >= 120) {
                    const d = lvl.wheelAcc > 0 ? 1 : -1
                    lvl.wheelAcc -= d * 120
                    lvl.stepBy(d)
                }
            }
        }
    }
    Item {
        id: chev
        anchors { right: parent.right; verticalCenter: track.verticalCenter }
        width: lvl.more ? lvl.u(26) : 0
        visible: lvl.more
        Text {
            anchors.centerIn: parent
            text: "expand_more"
            rotation: lvl.expanded ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: Tokens.slow; easing.type: Tokens.move } }
            color: cm.containsMouse ? lvl.pal.fg : lvl.pal.fgDim
            font.family: Tokens.font.icons
            font.pixelSize: lvl.u(18)
        }
        MouseArea { id: cm; anchors.fill: parent; anchors.margins: -lvl.u(6); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: lvl.opened() }
    }
}
