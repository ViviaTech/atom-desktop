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
//   "none"   Clear: the screen's wallpaper itself, sharp (`room` lines it up with the desktop)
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
    property string area: part              // whose choices it takes (Prefs.adds)
    property string style: Prefs.material(pal, part)
    property point origin: Qt.point(width / 2, height / 2)
    property real radius: -1
    property real veil: 0
    property var also: []                   // more blur for the same window (its own glass): one blur region per window
    property rect blurArea: Qt.rect(0, 0, 0, 0)    // whole: KWin's blur only there (window px; empty = the whole window)
    property var room: ({ left: 0, top: 0, right: 0, bottom: 0 })     // what the window leaves of its screen on each side (the wallpaper lines up)
    readonly property point inScreen: Qt.point(room.left, room.top)
    readonly property size wholeScreen: Qt.size(Math.max(1, width + room.left + room.right), Math.max(1, height + room.top + room.bottom))
    property point lensCenter: Qt.point(0, 0) // liquid: a lens of clearer glass round this point (the Atom core)
    property real lensRadius: 0               // its radius (<= 0: none)
    readonly property var info: Prefs.materialInfo(style)
    readonly property bool yours: !!info && Things.yours(info)   // one somebody added: what it's laid on says what it is
    readonly property bool solid: style === "solid" || style === "satin" || (yours && info.ground === "opaque")
    readonly property bool satin: style === "satin"
    readonly property bool aurora: style === "aurora"
    readonly property bool matte: style === "matte"
    readonly property bool glass: Prefs.materialBlurs(style)     // Blur, Sanded glass, or user "live" material over KWin blur
    readonly property bool transparent: Prefs.materialTransparent(style)
    readonly property bool liquid: style === "liquid"
    readonly property bool shadered: liquid || aurora
    readonly property bool sharp: transparent || style === "none" || style === "noise"
                                  || (yours && info.ground === "wallpaper" && !info.inputs.includes("frost"))
    readonly property bool pictured: !glass && !transparent && !liquid && style !== "veil" // hides what's behind
    // grainy: fine tactile grain on top from the material's manifest (Sanded glass 0.05, Satin 0.075, user materials)
    property bool grainy: Prefs.materialGrain(style) > 0.001 || style === "noise"
    readonly property url grain: Prefs.grain        // (owners that draw the grain themselves, over their scrims)
    property real grainAlpha: Prefs.materialGrain(style) > 0.001 ? Prefs.materialGrain(style) : Prefs.grainAlpha
    // its tint, and what keeps text readable over a window behind (not on the launcher and the power page: only the
    // wallpaper is behind them, and they measure it for their own scrims)
    readonly property var cover: bd.style === "veil" ? ({ color: "transparent", alpha: 0 })
                               : Prefs.coat(bd.area, bd.style, bd.pal, bd.part === "launcher" ? (bd.pal ? bd.pal.surfaceLowest : "#000000") : undefined)
    readonly property var lg: Prefs.glass(bd.area, bd.pal)
    // its own grain on top (false: the surface draws it itself, over what it lays on the backdrop: the
    // launcher's scrims; it must stay the top layer, or the veil and the scrims fade it)
    property bool grained: true
    readonly property real reach: Math.max(Math.hypot(origin.x, origin.y), Math.hypot(width - origin.x, origin.y),
                                           Math.hypot(origin.x, height - origin.y), Math.hypot(width - origin.x, height - origin.y))
    readonly property bool whole: radius < 0 || radius >= reach
    readonly property real r: whole ? reach : Math.max(0, radius)
    readonly property bool shows: visible && opacity > 0.001 && (whole || r >= 1)
    readonly property real dpr: window && window.devicePixelRatio ? window.devicePixelRatio : 1

    WindowBlur {
        window: bd.window
        screenName: bd.pal && bd.pal.output ? bd.pal.output : ""
        part: bd.part === "launcher" ? "launcher" : ""
        at: bd.inScreen
        shapes: (!bd.glass || !bd.shows ? []
              : bd.whole ? [bd.blurArea.width > 0 && bd.blurArea.height > 0
                            ? { x: bd.blurArea.x, y: bd.blurArea.y, width: bd.blurArea.width, height: bd.blurArea.height, radius: 0 }
                            : { x: 0, y: 0, width: bd.width, height: bd.height, radius: 0 }]
              : [{ x: bd.origin.x - bd.r, y: bd.origin.y - bd.r, width: 2 * bd.r, height: 2 * bd.r, radius: bd.r }]).concat(bd.also || [])
    }

    // the field, live and transparent materials (and the "veil" overlay), with what the place adds
    Material {
        anchors.fill: parent
        visible: bd.shows && !bd.liquid
        material: bd.style === "noise" ? "none" : bd.style === "veil" ? "clear" : bd.style
        pal: bd.pal
        screenPos: bd.inScreen
        screenSize: bd.wholeScreen
        veil: bd.veil
        tintColor: bd.cover.color
        tintAlpha: bd.cover.alpha
        grain: bd.grainy && bd.grained ? bd.grainAlpha : 0
        origin: bd.origin
        circle: bd.whole ? -1 : bd.r
        // a material that moves (one of yours asking for "time") moves on the launcher and the power page while
        // they show, never under Atom Settings (a window: it stands still, as under every app window)
        animate: bd.part === "launcher" && bd.shows
    }

    // Liquid glass: the card, which carries text (as the sheets and the app windows wear it). A window's (Atom Settings) is
    // KWin's own live glass when it's there; the launcher's and the power page's reads the wallpaper.
    Loader {
        anchors.fill: parent
        active: bd.shows && bd.liquid
        sourceComponent: Item {
            id: lq
            readonly property var vals: bd.pal && bd.pal.values ? bd.pal.values : ({})
            readonly property size screen: bd.wholeScreen
            readonly property bool live: bd.part === "windows" && bd.whole && LiveGlass.available
            Image {
                id: wallTex
                visible: false
                source: lq.live ? "" : lq.vals._wallFit ? "file://" + lq.vals._wallFit : bd.pal && bd.pal.wallpaper ? "file://" + bd.pal.wallpaper : ""
                sourceSize: Qt.size(Math.ceil(lq.screen.width), Math.ceil(lq.screen.height))
                mipmap: true
                smooth: true
                cache: false
                asynchronous: true
            }
            LiquidGlass {
                anchors.fill: parent
                visible: lq.live || wallTex.status === Image.Ready
                material: "card"
                body: bd.whole ? Qt.rect(0, 0, bd.width, bd.height)
                               : Qt.rect(bd.origin.x - bd.r, bd.origin.y - bd.r, 2 * bd.r, 2 * bd.r)
                radius: bd.whole ? 0 : bd.r
                restHeight: Math.min(bd.height, bd.whole ? 120 : 2 * bd.r)
                tintColor: bd.lg.color
                tintAmount: bd.lg.amount
                frost: bd.lg.frost
                hueColor: bd.cover.color
                hueAlpha: bd.cover.alpha
                dark: !(bd.pal && bd.pal.light)
                live: lq.live
                backdrop: lq.live ? null : wallTex
                backdropRect: Qt.rect(0, 0, lq.screen.width, lq.screen.height)
                screenPos: bd.inScreen
                viewport: lq.screen
            }
            LiquidGlass {       // the lens round the core: clearer glass, bending the wallpaper at its rim
                readonly property real lr: bd.lensRadius
                visible: !lq.live && bd.whole && lr > 1 && wallTex.status === Image.Ready
                x: bd.lensCenter.x - lr; y: bd.lensCenter.y - lr
                width: 2 * lr; height: 2 * lr
                material: "glass"
                shadow: 0
                dark: !(bd.pal && bd.pal.light)
                backdrop: wallTex
                backdropRect: Qt.rect(0, 0, lq.screen.width, lq.screen.height)
                screenPos: Qt.point(x + bd.inScreen.x, y + bd.inScreen.y)
                viewport: lq.screen
            }
            Rectangle {         // explicit owner veil only (e.g. power overlay dimming)
                anchors.fill: parent
                visible: bd.veil > 0.001 && bd.whole
                color: C.alpha(bd.pal ? bd.pal.surfaceLowest : "#000000", bd.veil)
            }
        }
    }
}
