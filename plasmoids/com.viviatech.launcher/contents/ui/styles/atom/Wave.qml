import QtQuick
import Atom
import Rice
import "Layout.js" as L

// The atom's rings drawn as standing waves, and its core as a ball of glass: one shader (wave.frag), fed by what the rings say of
// themselves (Orbit: r, lit, reveal, the turn). The strands swing from a timer (~30 a second, only while they show): a looping
// animation would redraw the whole launcher at the screen's refresh (the rice's rule).
ShaderEffect {
    id: wave
    required property var view              // the AtomView
    property color tint: view.rice.primary
    readonly property var m: view.m
    readonly property real u: Math.max(0.01, view.d(1) * view.k)
    readonly property var rings: { view.ringCount; return [0, 1, 2, 3].map(i => view.ringAt(i)) }
    readonly property real loopMax: m.loop * view.itemBoost
    readonly property real reach: Math.max(m.lone.radius, ...m.shells.map(s => s.radius)) + loopMax + 24
    width: 2 * reach * u; height: width
    x: view.cx - width / 2; y: view.cy - height / 2
    fragmentShader: "wave.frag.qsb"

    // a ring's loops, and how far it has turned (its opening's spiral too), counted in them
    function each(o) { return L.loopsEach(o.radius, o.span) }
    function four(f) { return Qt.vector4d(...rings.map(o => o && o.span > 0 ? f(o) : 0)) }
    property real t: 0
    Timer {
        interval: 33; repeat: true
        running: Tokens.speed > 0 && !Shell.screensOff && wave.view.visible && wave.view.stage.phase !== "closed"
        onTriggered: wave.t = (Date.now() % 11424) / 1000          // (a whole swing: 2 pi / 0.55 s)
    }
    readonly property real lens: view.lensAngle * Math.PI / 180
    readonly property real orb: m.core / 2 * view.coreBoost
    readonly property real glow: M.clamp(view.stage.atomT / 0.5)
    readonly property vector4d radii: four(o => o.r / u)
    readonly property vector4d lits: four(o => view.focusItem ? o.lit : 0)
    readonly property vector4d shows: four(o => o.reveal)
    readonly property vector4d counts: four(o => o.span * each(o))
    readonly property vector4d turns: four(o => (o.turnPos + o.spin * o.span / 360) * each(o))
    readonly property color col: tint
    readonly property color pri: view.rice.primary
    readonly property color ink: view.rice.fg
    readonly property vector4d veil: Qt.vector4d(view.rice.surfaceLowest.r, view.rice.surfaceLowest.g, view.rice.surfaceLowest.b, view.rice.light ? 1 : 0)
}
