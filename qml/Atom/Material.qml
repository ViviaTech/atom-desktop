import QtQuick
import QtQuick.Window

// One surface's cut of a screen's material field (atom/materials.py): every Atom surface wears its material
// through this, so the taskbar's islands, the launcher, the sheets and Atom's windows on one screen look the same.
// A material is a plugin (qml/Atom/materials/README.md): its function inside Atom's frame, built into one .qsb
// each. The built-in ones:
//   "solid"  the palette's tonal gradient          "satin"  the same, brighter light and fine grain
//   "aurora" the palette's accents as a soft mesh  "matte"  Sanded glass: the wallpaper frosted (_glassFull)
//   "none"   Clear: the wallpaper itself (_wallFit) "clear"  Blur: the veil alone (the owner puts KWin's blur
//                                                            under it: `blurs`)
// and yours (~/.config/atom-plasma/materials, `rice.py material add`), all found through Prefs.materialInfo().
// "liquid" (Liquid glass) isn't a field: owners draw LiquidGlass for it (Glass, Backdrop, LiquidBar), and this
// draws nothing; nor does it for an unknown material, or one whose shader fails to load (logged).
// Place it where the surface is and say where that is on its screen (`screenPos`, logical px; `screenSize`).
// The surface's own edge comes with it: corners (`radius`, < 0: square), a light along the top (`sheen`), a
// hairline rim (`rimA` -> `rimB` at `rimAlpha`), and a ripple's circle (`origin`, `circle` >= 0).
// `animate`: run the material's clock (materials that ask for "time") while it shows; owners set it only where a
// frame per refresh is affordable (never on the bar).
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

    readonly property var info: Prefs.materialInfo(m.material)
    readonly property bool field: !!m.info
    readonly property bool blurs: !!m.info && m.info.kind === "live"
    readonly property bool opaque: !!m.info && m.info.kind !== "live"     // hides whatever lies behind

    readonly property var vals: m.pal && m.pal.values ? m.pal.values : ({})
    readonly property real dpr: Window.window && Window.window.devicePixelRatio ? Window.window.devicePixelRatio : 1
    readonly property bool needsFrost: m.field && !!m.info.frost
    readonly property bool needsWall: m.field && !!m.info.wallpaper
    property real clock: 0
    property bool failed: false

    Image {
        id: frostPic
        visible: false
        asynchronous: true
        smooth: true
        source: !m.needsFrost ? "" : m.vals._glassFull ? "file://" + m.vals._glassFull : m.vals._wallpaper ? "file://" + m.vals._wallpaper : ""
        // made for the screen already: as is; else the wallpaper itself, small (it blurs on scaling)
        sourceSize: m.vals._glassFull ? Qt.size(0, 0) : Qt.size(480, 0)
    }
    Image {
        id: wallPic
        visible: false
        asynchronous: true
        smooth: true
        source: !m.needsWall ? "" : m.vals._wallFit ? "file://" + m.vals._wallFit : m.vals._wallpaper ? "file://" + m.vals._wallpaper : ""
        sourceSize: m.vals._wallFit ? Qt.size(0, 0)
                  : Qt.size(Math.ceil(m.screenSize.width * m.dpr), Math.ceil(m.screenSize.height * m.dpr))
    }
    onMaterialChanged: { m.failed = false; m.clock = 0 }
    // the clock of a moving material: only while it's wanted and seen (wraps every hour)
    FrameAnimation {
        running: m.animate && m.field && !!m.info.animated && m.visible && m.width > 0.5 && m.height > 0.5
        onTriggered: m.clock = (m.clock + frameTime) % 3600
    }
    ShaderEffect {
        id: fx
        anchors.fill: parent
        visible: m.field && !m.failed && m.width > 0.5 && m.height > 0.5
                 && (!m.needsFrost || frostPic.status === Image.Ready) && (!m.needsWall || wallPic.status === Image.Ready)
        fragmentShader: m.field ? Qt.resolvedUrl(m.info.qsb) : ""
        onStatusChanged: if (fx.status === ShaderEffect.Error && m.field) {
            m.failed = true
            console.warn("Atom Material: " + m.material + "'s shader didn't load, drawing nothing: " + fx.log)
        }
        readonly property size boxSize: Qt.size(width, height)
        readonly property point screenPos: m.screenPos
        readonly property size screenSize: m.screenSize
        readonly property real dpr: m.dpr
        readonly property real isLight: m.pal && m.pal.light ? 1 : 0
        readonly property real veil: m.veil
        readonly property real grain: m.grain
        readonly property real sheen: m.sheen
        readonly property real radius: m.radius
        readonly property real rimAlpha: m.rimAlpha
        readonly property real circle: m.circle
        readonly property point origin: m.origin
        readonly property color baseColor: m.pal ? m.pal.surfaceLowest : "#0d0f18"
        readonly property color highColor: m.pal ? m.pal.surfaceHigh : "#1c1f2e"
        readonly property color colA: m.pal ? m.pal.primary : "#7aa2f7"
        readonly property color colB: m.pal ? m.pal.secondary : "#bb9af7"
        readonly property color colC: m.pal ? m.pal.tertiary : "#7dcfff"
        readonly property color rimA: m.rimA
        readonly property color rimB: m.rimB
        readonly property real time: m.clock
        readonly property vector4d params: Prefs.materialParams(m.material)
        readonly property var frostTex: frostPic
        readonly property var wallTex: wallPic
    }
}
