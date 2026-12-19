import QtQuick
import Atom.Native
import Rice

// A full-window surface's backdrop in its screen's material (atom/materials.py; Prefs.material(pal, part)): the
// launcher and the power page wear the screen's "launcher" material, Atom Settings its "windows" one. The field
// materials are the same cut of the screen's field as every other surface (Material, qml/Atom/materials/):
//   "solid"  Solid: the palette's tonal gradient          "satin"  Satin: the same with grain and more light
//   "aurora" Aurora: the palette's accents as a mesh      "matte"  Sanded glass: the wallpaper blurred, grained
//   "clear"  Blur: KWin's live blur of whatever is behind, windows included
//   "liquid" Liquid glass: Atom LiquidGlass's card over the wallpaper (a lens round `lensCenter` if asked)
//   "none"   Clear: the screen's wallpaper itself, sharp (`offsetY` lines it up with the desktop)
//   "noise"  (legacy) Clear with Sanded glass's grain
//   "veil"   the veil alone (the power page over the launcher, which already wears the material)
//   yours    a material added with `atom material add`: its manifest says its kind, grain and blur
// All under a veil of the palette's darkest surface (`veil`, 0: none), with grain over it all when grainy. It
// fills a circle (a ripple: `origin`, `radius`) or, with radius < 0 (or past every corner), the whole window.
Item {
    id: bd
    required property var window            // the Window, for KWin's blur
    required property var pal               // RicePalette: the screen's materials, frost, wallpaper and colours
    property string part: "launcher"        // which of the screen's materials it wears: "launcher" | "windows"
    property string style: Prefs.material(pal, part)
    property point origin: Qt.point(width / 2, height / 2)
    property real radius: -1
    property real veil: 0.5
    property var also: []                   // more blur for the same window (its own glass): one blur region per window
    property rect blurArea: Qt.rect(0, 0, 0, 0)    // whole: KWin's blur only there (window px; empty = the whole window)
    property real offsetY: 0                // the window starts this far below its screen's top (the wallpaper lines up)
    property point lensCenter: Qt.point(0, 0) // liquid: a lens of clearer glass round this point (the Atom core)
    property real lensRadius: 0               // its radius (<= 0: none)
    readonly property var info: Prefs.materialInfo(style)
    readonly property bool yours: !!info && !info.builtin   // a material of yours: its manifest says what it is
    readonly property bool solid: style === "solid" || style === "satin" || (yours && info.kind === "opaque")
    readonly property bool satin: style === "satin"
    readonly property bool aurora: style === "aurora"
    readonly property bool matte: style === "matte"
    readonly property bool glass: Prefs.materialBlurs(style)     // Blur, or one of yours lying over KWin's blur
    readonly property bool liquid: style === "liquid"
    readonly property bool shadered: liquid || aurora
    readonly property bool sharp: style === "none" || style === "noise"     // the wallpaper itself, unblurred
                                  || (yours && info.kind === "wallpaper" && !info.frost)
    readonly property bool pictured: matte || sharp || solid || (yours && info.kind !== "live")  // hides what's behind
    // grainy: fine tactile grain on top (under a veil it would fade)
    property bool grainy: matte || satin || style === "noise" || (yours && info.grain > 0)
    readonly property url grain: Prefs.grain        // (owners that draw the grain themselves, over their scrims)
    property real grainAlpha: satin ? 0.075 : yours ? info.grain : Prefs.grainAlpha
    // its own grain on top (false: the surface draws it itself, over what it lays on the backdrop: the
    // launcher's scrims; it must stay the top layer, or the veil and the scrims fade it)
    property bool grained: true
    readonly property real reach: Math.max(Math.hypot(origin.x, origin.y), Math.hypot(width - origin.x, origin.y),
                                           Math.hypot(origin.x, height - origin.y), Math.hypot(width - origin.x, height - origin.y))
    readonly property bool whole: radius < 0 || radius >= reach
    readonly property real r: whole ? reach : Math.max(0, radius)
    readonly property bool shows: visible && opacity > 0.001 && (whole || r >= 1)
    readonly property real dpr: window && window.devicePixelRatio ? window.devicePixelRatio : 1

    BlurBehind {
        window: bd.window
        shapes: (!bd.glass || !bd.shows ? []
              : bd.whole ? [bd.blurArea.width > 0 && bd.blurArea.height > 0
                            ? { x: bd.blurArea.x, y: bd.blurArea.y, width: bd.blurArea.width, height: bd.blurArea.height, radius: 0 }
                            : { x: 0, y: 0, width: bd.width, height: bd.height, radius: 0 }]
              : [{ x: bd.origin.x - bd.r, y: bd.origin.y - bd.r, width: 2 * bd.r, height: 2 * bd.r, radius: bd.r }]).concat(bd.also || [])
    }

    // the field materials (and Blur's veil, and the "veil" style): one pass of the material's shader, no offscreen
    // buffers; a ripple is its circle
    Material {
        anchors.fill: parent
        visible: bd.shows && !bd.liquid
        material: bd.style === "noise" ? "none" : bd.style === "veil" ? "clear" : bd.style
        pal: bd.pal
        screenPos: Qt.point(0, bd.offsetY)
        screenSize: Qt.size(Math.max(1, bd.width), Math.max(1, bd.height + bd.offsetY))
        veil: bd.veil
        grain: bd.grainy && bd.grained ? bd.grainAlpha : 0
        origin: bd.origin
        circle: bd.whole ? -1 : bd.r
        // a material that moves (one of yours asking for "time") moves on the launcher and the power page while
        // they show, never under Atom Settings (a window: it stands still, as under every app window)
        animate: bd.part === "launcher" && bd.shows
    }

    // Liquid glass: LiquidGlass's card over the wallpaper (the launcher clears the windows away, so the wallpaper
    // is what lies behind). Whole, its body reaches past the window's edges (no rim); a ripple is a growing drop
    // of glass. Made only while liquid.
    Loader {
        anchors.fill: parent
        active: bd.shows && bd.liquid
        sourceComponent: Item {
            id: lq
            readonly property var vals: bd.pal && bd.pal.values ? bd.pal.values : ({})
            readonly property size screen: Qt.size(Math.max(1, bd.width), Math.max(1, bd.height + bd.offsetY))
            Image {
                id: wallTex
                visible: false
                source: lq.vals._wallFit ? "file://" + lq.vals._wallFit : bd.pal && bd.pal.wallpaper ? "file://" + bd.pal.wallpaper : ""
                sourceSize: Qt.size(Math.ceil(lq.screen.width), Math.ceil(lq.screen.height))
                mipmap: true
                smooth: true
                cache: false
                asynchronous: true
            }
            LiquidGlass {
                anchors.fill: parent
                visible: wallTex.status === Image.Ready
                material: "card"
                readonly property real past: 240
                body: bd.whole ? Qt.rect(-past, -past, bd.width + 2 * past, bd.height + 2 * past)
                               : Qt.rect(bd.origin.x - bd.r, bd.origin.y - bd.r, 2 * bd.r, 2 * bd.r)
                radius: bd.whole ? 0 : bd.r
                restHeight: Math.max(120, Math.min(bd.height, 2 * bd.r))
                frost: 18               // (a whole screen of it: frosted enough to read as glass, not the wallpaper)
                dark: !(bd.pal && bd.pal.light)
                backdrop: wallTex
                backdropRect: Qt.rect(0, 0, lq.screen.width, lq.screen.height)
                screenPos: Qt.point(0, bd.offsetY)
                viewport: lq.screen
            }
            LiquidGlass {       // the lens round the core: clearer glass, bending the wallpaper at its rim
                readonly property real lr: bd.lensRadius
                visible: bd.whole && lr > 1 && wallTex.status === Image.Ready
                x: bd.lensCenter.x - lr; y: bd.lensCenter.y - lr
                width: 2 * lr; height: 2 * lr
                material: "lens"
                shadow: 0
                dark: !(bd.pal && bd.pal.light)
                backdrop: wallTex
                backdropRect: Qt.rect(0, 0, lq.screen.width, lq.screen.height)
                screenPos: Qt.point(x, y + bd.offsetY)
                viewport: lq.screen
            }
            Rectangle {         // the owner's veil
                anchors.fill: parent
                visible: bd.veil > 0.001 && bd.whole
                color: C.alpha(bd.pal ? bd.pal.surfaceLowest : "#000000", bd.veil)
            }
        }
    }
}
