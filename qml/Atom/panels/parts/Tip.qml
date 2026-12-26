import QtQuick
import Atom
import Rice

// The name of what is only a glyph, beside it after a short rest (a tooltip window would lie over the panel): on(item) as the
// pointer or the keys come to it, off(item) as they go (off(): whichever it was). What it says is the item's `hint`.
Rectangle {
    id: tip
    required property RicePalette pal
    property real ui: 1
    property string log: ""                     // tests: what its line in the log starts with
    property Item at: null
    property bool up: false
    property string text: ""
    function u(n) { return Math.round(n * ui) }
    function on(it) { at = it; soon.restart() }
    function off(it) { if (!it || at === it) { at = null; soon.stop(); up = false } }
    function show() {
        text = at && at.visible ? String(at.hint || at.stopLabel || "") : ""
        if (!text) return
        const r = at.mapToItem(parent, 0, 0, at.width, at.height), w = words.implicitWidth + 2 * u(10), h = words.implicitHeight + 2 * u(5)
        x = Math.round(Math.max(0, Math.min(parent.width - w, r.x + r.width / 2 - w / 2)))
        y = Math.round(at.stopKind !== "pillar" && r.y + r.height + u(6) + h <= parent.height ? r.y + r.height + u(6) : Math.max(0, r.y - h - u(6)))
        up = true
        if (Shell.debug && log) console.warn("ATOM", log, "hint", JSON.stringify(text))
    }
    Timer { id: soon; interval: 450; onTriggered: tip.show() }

    z: 5
    width: words.implicitWidth + 2 * u(10); height: words.implicitHeight + 2 * u(5)
    radius: u(9)
    color: pal.surfaceHighest
    border.width: 1
    border.color: C.alpha(pal.edge, 0.16)
    visible: opacity > 0.01
    opacity: up ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
    Text { id: words; anchors.centerIn: parent; text: tip.text; color: tip.pal.fg; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: tip.u(12) }
}
