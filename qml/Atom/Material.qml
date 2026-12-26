pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import Rice

// One surface's cut of a screen's material field (atom/materials.py): every Atom surface wears its material
// through this, so the taskbar's islands, the launcher, the sheets and Atom's windows on one screen look the same.
// A material is a plugin (qml/Atom/materials/README.md): its function inside Atom's frame, built into one .qsb
// each. The built-in ones:
//   "solid"  the palette's tonal gradient          "satin"  the same, brighter light and fine grain
//   "aurora" the palette's accents as a soft mesh  "matte"  Sanded glass: the wallpaper frosted (_glassFull)
//   "none"   Clear: the wallpaper itself (_wallFit) "clear"  Blur: the veil alone (the owner puts KWin's blur
//                                                            under it: `blurs`)
// and the ones people add (atom/addons), all found through Prefs.materialInfo().
// "liquid" (Liquid glass) isn't a field: owners draw LiquidGlass for it (Glass, Backdrop, the bar's islands style), and this
// draws nothing; nor does it for an unknown material, or one whose shader fails to load (logged).
// Place it where the surface is and say where that is on its screen (`screenPos`, logical px; `screenSize`).
// The surface's own edge comes with it: corners (`radius`, < 0: square), a light along the top (`sheen`), a
// hairline rim (`rimA` -> `rimB` at `rimAlpha`), and a ripple's circle (`origin`, `circle` >= 0).
// `animate`: run the material's clock (materials that ask for "time") while it shows; owners set it only where a
// frame per refresh is affordable (never on the bar).
//
// A new wallpaper (new pictures) or another material fades in over the old one, as Plasma's image wallpaper fades
// its new picture in over the old, as long and along the same curve (the palette's `_wallFade`, atom/kde.py), and
// as KWin's atom_glass fades the material under app windows: up to three layers draw the field, bottom to top,
// each with its own material, pictures and colours. A new one waits unseen until its pictures are up, then fades
// in; once it's all there the ones under it go (and their pictures with them). A change during a fade starts from
// what's on screen: the fading layer stops where it is and the newest fades in over both. The colours of the top
// layer glide with the palette, as everything else does.
Item {
    id: m
    property string material: "solid"
    property var pal: null                          // the screen's RicePalette
    property point screenPos: Qt.point(0, 0)
    property size screenSize: Qt.size(Math.max(1, width), Math.max(1, height))
    property real radius: -1
    property real veil: 0                           // the screen's darkest surface over the field
    property real grain: m.info ? m.info.grain : 0
    property real sheen: 0
    property color rimA: "white"
    property color rimB: "white"
    property real rimAlpha: 0
    property point origin: Qt.point(width / 2, height / 2)
    property real circle: -1
    property bool animate: false
    // composable local tint/scrim layer drawn inside the same shape/ripple mask
    property color tintColor: "transparent"
    property real tintAlpha: 0

    readonly property var info: Prefs.materialInfo(m.material)
    readonly property bool field: !!m.info
    readonly property bool blurs: !!m.info && m.info.ground === "live"
    readonly property bool transparent: !!m.info && m.info.ground === "transparent"
    readonly property bool opaque: !!m.info && (m.info.ground === "opaque" || m.info.ground === "wallpaper")     // hides whatever lies behind

    readonly property var vals: m.pal && m.pal.values ? m.pal.values : ({})
    readonly property real dpr: Window.window && Window.window.devicePixelRatio ? Window.window.devicePixelRatio : 1
    readonly property bool needsFrost: m.field && m.info.inputs.includes("frost")
    readonly property bool needsWall: m.field && m.info.inputs.includes("wallpaper")
    property real clock: 0
    readonly property bool failed: !!m.front && m.front.failed

    // What the field is drawn from now: the material and its pictures (null: not a field). A change of either
    // fades; the colours aren't in it (they glide).
    readonly property var look: !m.field ? null : ({
        material: m.material,
        qsb: m.info.qsb,
        opaque: m.opaque,
        frost: !m.needsFrost ? "" : m.vals._glassFull ? "file://" + m.vals._glassFull : m.vals._wallpaper ? "file://" + m.vals._wallpaper : "",
        // made for the screen already: as is; else the wallpaper itself, small (it blurs on scaling)
        frostSize: m.vals._glassFull ? Qt.size(0, 0) : Qt.size(480, 0),
        wall: !m.needsWall ? "" : m.vals._wallFit ? "file://" + m.vals._wallFit : m.vals._wallpaper ? "file://" + m.vals._wallpaper : "",
        wallSize: m.vals._wallFit ? Qt.size(0, 0)
                : Qt.size(Math.ceil(m.screenSize.width * m.dpr), Math.ceil(m.screenSize.height * m.dpr))
    })
    // Plasma's wallpaper fade: its length (at the animation speed) and its curve
    readonly property var fadeSpec: m.vals._wallFade || ({})
    readonly property int fadeMs: Tokens.ms(m.fadeSpec.ms !== undefined ? m.fadeSpec.ms : 1000)
    readonly property int fadeCurve: Easing[m.fadeSpec.curve] ?? Easing.Linear

    property bool built: false
    onLookChanged: m.sync()
    Component.onCompleted: { m.built = true; m.sync() }
    onMaterialChanged: m.clock = 0
    // the clock of a moving material: only while it's wanted and seen (wraps every hour)
    FrameAnimation {
        running: m.animate && m.field && m.info.inputs.includes("time") && m.visible && m.width > 0.5 && m.height > 0.5
        onTriggered: m.clock = (m.clock + frameTime) % 3600
    }

    // ---- the layers
    readonly property var layers: [l0, l1, l2]
    property int count: 0                           // layers in use (their levels 0 .. count - 1)
    readonly property var front: m.layerAt(m.count - 1)

    function layerAt(level) {
        for (const l of m.layers)
            if (l.level === level && level >= 0)
                return l
        return null
    }
    function samePictures(a, b) {
        return !!a && !!b && a.material === b.material && a.frost === b.frost && a.wall === b.wall
    }
    // what a layer shows of itself: its fade, times what the layers over it leave of it (one that covers hides
    // what's under it by being drawn over it; one that doesn't, or failed, fades it out; once one that covers is
    // all there, nothing under it shows)
    function share(f) {
        if (f.level < 0 || !f.started)
            return 0
        let s = f.t
        for (const o of m.layers) {
            if (o.level <= f.level || !o.started)
                continue
            if (!o.covers)
                s *= 1 - o.t
            else if (o.t >= 1)
                return 0
        }
        return s
    }

    function sync() {
        if (!m.built)
            return
        const want = m.look
        if (!want) {
            m.dropBelow(-1)
            return
        }
        let top = m.front
        // a layer not seen yet goes (nothing on screen changes), and the fade under it goes on
        if (top && !top.started && m.count > 1 && !m.samePictures(top.look, want)) {
            const under = m.layerAt(m.count - 2)
            if (m.samePictures(under.look, want)) {
                m.release(top)
                m.count -= 1
                under.live = true
                under.resume()
                top = under
            }
        }
        if (!top) {
            m.push(want, true)              // the first: at once, nothing to fade from
        } else if (!top.started || m.samePictures(top.look, want)) {
            top.look = want                 // not seen yet, or only a size changed: it just takes it
        } else if (m.count < 3) {
            top.freeze()                    // the new one fades in from what's on screen now
            m.push(want, false)
        }
        // (three already: the top one fades on, and this follows when it's done: done())
    }
    function push(want, instant) {
        for (const l of m.layers) {
            if (l.level >= 0)
                continue
            l.instant = instant
            l.t = 0
            l.started = false
            l.live = true
            l.level = m.count
            m.count += 1
            l.look = want
            l.tryBegin()                    // (its pictures may be there already)
            return
        }
    }
    function release(f) {
        f.halt()
        f.level = -1
        f.look = null
        f.started = false
        f.t = 0
    }
    // drops every layer under `keep` (-1: all of them)
    function dropBelow(keep) {
        for (const l of m.layers)
            if (l.level >= 0 && l.level < keep || keep < 0 && l.level >= 0)
                m.release(l)
        if (keep >= 0) {
            const k = m.layerAt(keep)
            if (k)
                k.level = 0
            m.count = k ? 1 : 0
        } else {
            m.count = 0
        }
    }
    // a fade has ended: what's under it goes, and what the palette wants now (it may have moved on) comes next
    function done(f) {
        if (f.level !== m.count - 1)
            return
        m.dropBelow(f.level)
        m.sync()
    }

    component Layer: ShaderEffect {
        id: f
        property var look: null
        property int level: -1                      // its place, 0 = the bottom (-1: unused)
        property real t: 0                          // its fade, 0..1
        property bool started: false                // it has begun to show (its pictures came)
        property bool instant: false                // shows at once when they come (the first layer)
        property bool live: true                    // its colours follow the palette (else they're held as they were)
        readonly property bool failed: f.status === ShaderEffect.Error
        readonly property bool pictures: !!f.look && (!f.look.frost || fp.status === Image.Ready) && (!f.look.wall || wp.status === Image.Ready)
        readonly property bool settled: !!f.look && f.pictures || !!f.look && (fp.status === Image.Error || wp.status === Image.Error)
        readonly property bool covers: f.pictures && !f.failed && !!f.look && f.look.opaque
        onSettledChanged: f.tryBegin()
        onFailedChanged: if (f.failed && f.look)
            console.warn("Atom Material: " + f.look.material + "'s shader didn't load, drawing nothing: " + f.log)

        function tryBegin() {
            if (f.started || !f.settled || f.level !== m.count - 1)
                return
            f.started = true
            if (f.instant || m.fadeMs <= 1) {
                f.t = 1
                m.done(f)
                return
            }
            anim.from = 0
            anim.duration = m.fadeMs
            anim.start()
        }
        function halt() {
            anim.stop()
        }
        function freeze() {
            anim.stop()
            f.fbase = f.baseColor
            f.fhigh = f.highColor
            f.fa = f.colA
            f.fb = f.colB
            f.fc = f.colC
            f.flight = f.isLight
            f.live = false
        }
        function resume() {
            if (!f.started || f.t >= 1)
                return
            anim.from = f.t
            anim.duration = Math.max(1, Math.round(m.fadeMs * (1 - f.t)))
            anim.start()
        }
        NumberAnimation {
            id: anim
            target: f
            property: "t"
            to: 1
            easing.type: m.fadeCurve
            onFinished: if (f.t >= 1) m.done(f)
        }

        anchors.fill: parent
        z: f.level
        opacity: m.share(f)
        visible: f.level >= 0 && f.started && f.pictures && !f.failed && f.opacity > 0.002 && m.width > 0.5 && m.height > 0.5
        // (an unused layer keeps a material's shader, Solid's when this one isn't a field (Liquid glass): an empty one is
        // Qt's default, which wants a `source` and says so in the log for each)
        fragmentShader: f.look ? f.look.qsb : m.field ? m.info.qsb : Qt.resolvedUrl("materials/solid/material.frag.qsb")

        Image {
            id: fp
            visible: false
            asynchronous: true
            smooth: true
            source: f.look ? f.look.frost : ""
            sourceSize: f.look ? f.look.frostSize : Qt.size(0, 0)
        }
        Image {
            id: wp
            visible: false
            asynchronous: true
            smooth: true
            source: f.look ? f.look.wall : ""
            sourceSize: f.look ? f.look.wallSize : Qt.size(0, 0)
        }
        // the colours it holds once another came over it
        property color fbase
        property color fhigh
        property color fa
        property color fb
        property color fc
        property real flight

        readonly property size boxSize: Qt.size(width, height)
        readonly property point screenPos: m.screenPos
        readonly property size screenSize: m.screenSize
        readonly property real dpr: m.dpr
        readonly property real isLight: !f.live ? f.flight : m.pal && m.pal.light ? 1 : 0
        readonly property real veil: m.veil
        readonly property real grain: m.grain
        readonly property real sheen: m.sheen
        readonly property real radius: m.radius
        readonly property real rimAlpha: m.rimAlpha
        readonly property real circle: m.circle
        readonly property point origin: m.origin
        readonly property color baseColor: !f.live ? f.fbase : m.pal ? m.pal.surfaceLowest : "#0d0f18"
        readonly property color highColor: !f.live ? f.fhigh : m.pal ? m.pal.surfaceHigh : "#1c1f2e"
        readonly property color colA: !f.live ? f.fa : m.pal ? m.pal.primary : "#7aa2f7"
        readonly property color colB: !f.live ? f.fb : m.pal ? m.pal.secondary : "#bb9af7"
        readonly property color colC: !f.live ? f.fc : m.pal ? m.pal.tertiary : "#7dcfff"
        readonly property color rimA: m.rimA
        readonly property color rimB: m.rimB
        readonly property real time: m.clock
        readonly property vector4d params: f.look ? Prefs.materialParams(f.look.material) : Qt.vector4d(0, 0, 0, 0)
        readonly property vector4d tint: Qt.vector4d(m.tintColor.r, m.tintColor.g, m.tintColor.b, Math.max(0, Math.min(1, m.tintAlpha)))
        readonly property var frostTex: fp
        readonly property var wallTex: wp
    }
    Layer { id: l0 }
    Layer { id: l1 }
    Layer { id: l2 }
}
