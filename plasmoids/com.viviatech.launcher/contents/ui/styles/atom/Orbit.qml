import QtQuick
import Rice
import "Layout.js" as L

// One ring of the atom: its items evenly on a circle round the core, the slot at 9 o'clock holding the current item (the
// next one below it). The pointer picks an item where it is (`picked`; the ring doesn't turn under it). The ring you're on
// lifts out and its focused item grows in place: nothing shifts along the ring on hover, so moving the pointer across the
// icons stays rock-solid; the other rings rest a little smaller.
// A long ring shows `window` items at a time; the rest come round through the far side, fading there. Only what shows
// exists: a delegate is a place on the ring (`slots` of them), and an item leaving the window hands its place to the one
// coming in.
// Its line is the atom's (Wave.qml or Haze.qml draws every ring in one pass from `r`, `lit`, `reveal` and the turn).
// Its motion runs on springs (Rice Spring): the turn, the lift and the light keep their speed when a key repeats or the
// target moves mid-way (Behaviors restarted their curve and stuttered).
Item {
    id: ring
    required property var view              // the AtomView
    required property int index             // 0 = the innermost
    property var items: []                  // [{ name, icon, art, ... }]
    property real radius: 300               // design px (view.d)
    property real size: 66                  // an item's diameter (design px); a game's art can have its own
    property int window: L.WINDOW
    property string name: ""
    property int marked: -1                 // the item that rules another ring (Apps' category): lit wherever the focus is
    readonly property bool active: view.at === index
    readonly property int count: items.length
    readonly property bool lengthy: count > window
    readonly property int span: lengthy ? window : count        // the items a whole turn holds
    readonly property int slots: lengthy ? window + 1 : count
    property real reveal: 1                 // the opening's spiral: 0 in the core, 1 out on the ring
    property real fresh: 1                  // new items coming out from the core (arrive)
    NumberAnimation { id: arriving; target: ring; property: "fresh"; from: 0; to: 1; duration: Tokens.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
    function arrive() { arriving.restart() }
    // handed over between rings: the light, and the lift
    Spring { id: litS; to: ring.active ? 1 : 0; stiffness: 13; epsilon: 0.002 }
    readonly property real lit: litS.value
    Spring { id: liftS; to: ring.active ? 1 : 0; stiffness: 14; epsilon: 0.002 }
    readonly property real r: view.d(radius + view.m.lift * liftS.value) * view.k * reveal
    // where it will rest (the lens heads there, not to a radius still moving)
    readonly property real restR: view.d(radius + (active ? view.m.lift : 0)) * view.k * reveal
    readonly property real spin: -150 * (1 - reveal)
    signal hovered(int i)
    signal unhovered(int i)
    signal clicked(int i)
    signal rightClicked(int i, Item tile)
    anchors.fill: parent

    function d(px) { return view.d(px) * view.k }
    function mod(a, n) { return ((a % n) + n) % n }
    function wrapC(x, n) { return ((x % n) + n + n / 2) % n - n / 2 }     // -n/2 .. n/2 (works for fractions)

    // ------------------------------------------------------------------ the turn
    property int turnTo: 0                  // unbounded: the slot's item is turnTo mod count
    Spring { id: turnS; to: ring.turnTo; stiffness: 16; epsilon: 0.002 }
    readonly property real turnPos: turnS.value
    property int picked: -1
    readonly property int slotIndex: count ? mod(turnTo, count) : 0
    readonly property int focusIndex: picked >= 0 ? picked : slotIndex
    readonly property var focusItem: items[focusIndex] || null
    readonly property Item focusDelegate: delegateOf(focusIndex)
    function turn(dd) { turnTo += dd }
    function goTo(i) {      // an item to the slot, the short way
        picked = -1
        if (count) turnTo += wrapC(i - mod(turnTo, count), count)
    }
    function bring() { if (picked >= 0) goTo(picked) }          // the pointer's pick to the slot
    function resetTurn() { picked = -1; turnTo = 0; turnS.jump(0) }      // back to the first at once (new items)

    // a place `s` of the ring holds the item whose unbounded number is nearest the turn; that item's number from there is
    // its number mod count
    function placeOf(s) { return slots ? s + slots * Math.round((turnPos - s) / slots) : 0 }
    function delegateOf(i) {
        if (!count || !rep.count) return null
        const u = i + count * Math.round((turnPos - i) / count)
        return Math.abs(u - turnPos) > slots / 2 ? null : rep.itemAt(mod(u, slots))
    }
    function angleAt(u) { return 180 - (u - turnPos) * 360 / Math.max(1, span) + spin }      // deg, clockwise from 3 o'clock
    function fadeAt(u) { return lengthy ? M.clamp(span / 2 - Math.abs(u - turnPos)) : 1 }
    function restAngle(i) { return 180 - (count ? wrapC(i - turnTo, count) * 360 / span : 0) + spin }   // once it has turned
    // the item that will sit nearest angle `pa` (deg) once the ring has finished turning (-1: none shows there)
    function landingAt(pa) {
        if (!count) return -1
        const o = Math.round(wrapC(180 - pa, 360) * span / 360)
        return lengthy && Math.abs(o) > (span - 1) / 2 ? -1 : mod(turnTo + o, count)
    }

    // ------------------------------------------------------------------ the sizes
    function sizeAt(it) { return it && it.art && view.m.game ? view.m.game : size }
    function focusScale(it) { return Math.min(view.m.focus, Math.max(1, view.m.max / sizeAt(it))) }
    function scaleOf(i) { return !active ? view.m.rest : i === focusIndex ? focusScale(items[i]) : i === view.hint ? view.m.hint : 1 }
    function shown() { const out = []; for (let s = 0; s < rep.count; s++) { const n = rep.itemAt(s); if (n && n.visible) out.push(n) } return out }

    Repeater {
        id: rep
        model: ring.slots
        delegate: Node {
            orbit: ring
            readonly property real a: ring.angleAt(place) * Math.PI / 180
            readonly property real out: ring.r * M.lerp(0.72, 1, ring.fresh)
            x: ring.view.cx + out * Math.cos(a) - width / 2
            y: ring.view.cy + out * Math.sin(a) - height / 2
        }
    }
}
