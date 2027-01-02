import QtQuick
import Atom
import Rice

// The Games page's scene: the art of the game in focus across the screen, whole and sharp, its reflection under it and the shades the
// words need, all opaque and in one pass per game (shelf.frag). With a depth map (atom/depth.py) the art is a window: it's looked at
// from where the pointer is, or from the tile in focus, and who's in front moves against what's behind.
//   want     { art, near, light: how bright the art is under the words } (pictures' urls), or null: nothing of it (it fades out)
//   gaze     where it's looked at from, -1 .. 1 each way
// A new game fades in over the last one, sliding in a little from the side it's on. Three slots: the newest goes into one that's out of
// sight, so flying along the shelf never pops; one just left is there again at once.
Item {
    id: ss
    required property var stage
    property var want: null
    property point gaze: Qt.point(0, 0)
    property int side: 1                    // the next one comes from the right (1) or the left (-1)
    readonly property var room: stage.gamesRoom
    readonly property real k: room.k
    readonly property size away: Qt.size(34 * k, 13 * k)            // px between the nearest and the farthest, at the most
    readonly property bool covers: shown > 0.996 && opacity > 0.996 && slots.some(s => s.level > 0.996)      // (nothing under it shows)
    property real shown: want ? 1 : 0
    Behavior on shown { NumberAnimation { duration: Tokens.ms(460); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmMove } }
    onShownChanged: if (shown < 0.004 && !want) for (const s of slots) s.drop()
    visible: shown > 0.004

    Spring { id: lookX; to: Tokens.speed > 0 ? ss.gaze.x : 0; stiffness: 4.5; epsilon: 0.0008 }
    Spring { id: lookY; to: Tokens.speed > 0 ? ss.gaze.y : 0; stiffness: 4.5; epsilon: 0.0008 }

    readonly property var slots: [s0, s1, s2]
    property Slot newest: null
    property int count: 0
    onWantChanged: see()
    function see() {
        const w = want
        if (!w) { newest = null; return }
        if (newest && newest.of && newest.of.art === w.art) { newest.of = w; return }
        // the same game again, a top one that never came up, one that's out of sight; else the newest waits for one (settled())
        const free = slots.filter(s => s !== newest || s.level < 0.004).filter(s => s.level < 0.004 || s.covered)
        const s = free.find(x => x.of && x.of.art === w.art) || (newest && newest.level < 0.004 ? newest : free.sort((a, b) => a.z - b.z)[0])
        if (!s) return
        s.take(w, ++count, newest && newest.level > 0.004 ? side : 0)
        newest = s
    }
    function settled() { if (want && (!newest || !newest.of || newest.of.art !== want.art)) see() }

    component Slot: ShaderEffect {
        id: sl
        property var of: null
        property real level: 0
        readonly property bool ready: !!sl.of && whole.status === Image.Ready && little.status === Image.Ready && depth.status !== Image.Loading
        readonly property bool covered: ss.slots.some(s => s !== sl && s.z > sl.z && s.level > 0.996)
        function take(w, n, from) { rise.stop(); sl.level = 0; sl.of = w; sl.z = n; slide.jump(from * 30 * ss.k); slide.to = 0; if (sl.ready) rise.start() }
        function drop() { rise.stop(); sl.level = 0; sl.of = null }
        onReadyChanged: if (ready && level < 1 && ss.newest === sl) rise.start()
        NumberAnimation { id: rise; target: sl; property: "level"; to: 1; duration: Tokens.ms(520); easing.type: Easing.InOutQuad; onFinished: ss.settled() }
        Spring { id: slide; stiffness: 6; epsilon: 0.05 }
        anchors.fill: parent
        opacity: level
        visible: level > 0.004 && !covered
        blending: level < 1
        fragmentShader: "shelf.frag.qsb"
        Image { id: whole; visible: false; asynchronous: true; source: sl.of ? sl.of.art : ""; sourceSize.width: Math.round(ss.width * (ss.stage.devicePixelRatio || 1)) }
        Image { id: depth; visible: false; asynchronous: true; source: sl.of ? sl.of.near || "" : "" }
        Image { id: little; visible: false; asynchronous: true; source: sl.of ? sl.of.art : ""; sourceSize.width: 40 }
        readonly property Item art: whole
        readonly property Item near: depth
        readonly property Item soft: little
        readonly property size size: Qt.size(width, height)
        readonly property size tiny: Qt.size(Math.max(1, little.implicitWidth), Math.max(1, little.implicitHeight))
        readonly property real artH: whole.implicitWidth > 0 ? width * whole.implicitHeight / whole.implicitWidth : ss.room.art
        // (it gives way to the shelf wherever that stands on this screen)
        readonly property real gone: Math.min(0.97, ss.room.line * 1.128 / Math.max(1, artH))
        readonly property size melt: Qt.size(gone * 0.68, gone)
        readonly property real deep: depth.status === Image.Ready ? 1 : 0
        readonly property point par: Qt.point(M.clamp(slide.value - lookX.value * ss.away.width, -ss.away.width, ss.away.width), -lookY.value * ss.away.height)
        readonly property color veil: ss.stage.look.surfaceLowest
        readonly property real u: ss.k
        readonly property var light: (sl.of && sl.of.light) || ({})
        readonly property bool pale: !!ss.stage.look.light
        readonly property vector4d shades: Qt.vector4d(pale ? 0.86 : M.lerp(0.34, 0.92, M.clamp((light.hero ?? 0.3) * 1.1)),
                                                       M.lerp(0.2, 0.95, M.clamp((light.top ?? 0.3) * 1.15)),
                                                       M.lerp(0.44, 0.74, M.clamp((light.top ?? 0.3) * 1.1)), pale ? 1 : 0)
    }
    Slot { id: s0 }
    Slot { id: s1 }
    Slot { id: s2 }
}
