import QtQuick
import QtQuick.Window

// One surface's cut of a screen's material field (atom/materials.py, drawn by material.frag): every Atom surface
// wears its material through this, so the taskbar's islands, the launcher, the sheets and Atom's windows on one
// screen look the same. The field materials:
//   "solid"  the palette's tonal gradient          "satin"  the same, brighter light and fine grain
//   "aurora" the palette's accents as a soft mesh  "matte"  Sanded glass: the wallpaper blurred (_glassFull)
//   "none"   Clear: the wallpaper itself (_wallFit) "clear"  Blur: the veil alone (the owner puts KWin's blur
//                                                            under it: `blurs`)
// "liquid" (Liquid glass) isn't a field: owners draw LiquidGlass for it (Glass, Backdrop, LiquidBar), and this
// draws nothing.
// Place it where the surface is and say where that is on its screen (`screenPos`, logical px; `screenSize`).
// The surface's own edge comes with it: corners (`radius`, < 0: square), a light along the top (`sheen`), a
// hairline rim (`rimA` -> `rimB` at `rimAlpha`), and a ripple's circle (`origin`, `circle` >= 0).
Item {
    id: m
    property string material: "solid"
    property var pal: null                          // the screen's RicePalette
    property point screenPos: Qt.point(0, 0)
    property size screenSize: Qt.size(Math.max(1, width), Math.max(1, height))
    property real radius: -1
    property real veil: 0                           // the screen's darkest surface over the field
    property real grain: material === "matte" ? Prefs.grainAlpha : material === "satin" ? 0.075 : 0
    property real sheen: 0
    property color rimA: "white"
    property color rimB: "white"
    property real rimAlpha: 0
    property point origin: Qt.point(width / 2, height / 2)
    property real circle: -1

    readonly property int mode: ({ solid: 0, satin: 1, aurora: 2, matte: 3, none: 4, clear: 5 })[material] ?? -1
    readonly property bool field: mode >= 0
    readonly property bool blurs: material === "clear"
    readonly property bool opaque: mode >= 0 && mode <= 4      // hides whatever lies behind (the wallpaper's own: 3, 4)

    readonly property var vals: pal && pal.values ? pal.values : ({})
    readonly property real dpr: Window.window && Window.window.devicePixelRatio ? Window.window.devicePixelRatio : 1
    readonly property bool hasPicture: mode === 3 || mode === 4
    readonly property string pictureSource: !hasPicture ? ""
        : mode === 3 ? (vals._glassFull ? "file://" + vals._glassFull : vals._wallpaper ? "file://" + vals._wallpaper : "")
        : (vals._wallFit ? "file://" + vals._wallFit : vals._wallpaper ? "file://" + vals._wallpaper : "")
    readonly property bool fitted: mode === 3 ? !!vals._glassFull : !!vals._wallFit

    Image {
        id: picture
        visible: false
        asynchronous: true
        smooth: true
        source: m.pictureSource
        // made for the screen already: as is; else the wallpaper itself, small for the frost (it blurs on scaling)
        sourceSize: m.fitted ? Qt.size(0, 0) : m.mode === 3 ? Qt.size(480, 0)
                  : Qt.size(Math.ceil(m.screenSize.width * m.dpr), Math.ceil(m.screenSize.height * m.dpr))
    }
    ShaderEffect {
        anchors.fill: parent
        visible: m.field && m.width > 0.5 && m.height > 0.5 && (!m.hasPicture || picture.status === Image.Ready)
        fragmentShader: Qt.resolvedUrl("material.frag.qsb")
        readonly property size boxSize: Qt.size(width, height)
        readonly property point screenPos: m.screenPos
        readonly property size screenSize: m.screenSize
        readonly property real dpr: m.dpr
        readonly property real mode: m.mode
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
        readonly property var picTex: picture
    }
}
