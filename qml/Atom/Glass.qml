import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Window

// The one glass for every shell panel (the sheet, notification cards, the on-screen keyboard, the game menu): a
// surface in its screen's material (`material`, atom/materials.py) with the same edge everywhere: a breath of
// white light along the top (`sheen`), a hairline rim running rimA -> rimB like the bar's islands, and a soft
// neutral shadow (`lift`).
//   material ""       obsidian over KWin's blur (BlurBehind on the window, set by whoever owns it): `fill` at
//            "clear"  `fillAlpha`. Blur is this: the owner keeps KWin's blur under it.
//   field materials   solid, satin, aurora, matte (Sanded glass), none (Clear) and yours: the screen's field cut
//                     to this shape (Atom Material) under `veil`; needs `pal`, `screenSize` and `screenPos` (where
//                     it is on its screen). They hide what's behind: the owner drops KWin's blur (`blurs` false),
//                     but for one of yours of the "live" kind, which lies over it.
//   "liquid"          LiquidGlass's card over the wallpaper, aligned at `screenPos`; `live` (the owner sets it
//                     from LiveGlass.available): drawn by KWin over what really lies behind the window, other
//                     windows included (`liveActive` says it is: the owner's KWin blur under it must go).
// Size it like a Rectangle.
Item {
    id: g
    property real radius: 24
    property color fill: "#12131a"
    property real fillAlpha: 0.8
    property color rimA: "white"
    property color rimB: "white"
    property real rimAlpha: 0.5
    property real sheen: 0.06               // the white light at the top (0 = none)
    property real lift: 1                   // 0..1: how far it stands off what's below (shadow strength)
    property string material: ""
    property string area: ""                // composable local modifier area ("sheets", "windows", ...; "" = none)
    property var pal: null
    property size screenSize: Qt.size(0, 0)
    property point screenPos: Qt.point(0, 0)
    property bool live: false
    // base material veil comes from the material manifest (0 for all built-ins); local adjustments use surface_modifiers
    property real veil: Prefs.surfaceVeil(material)

    readonly property bool placed: !!pal && screenSize.width > 1 && screenSize.height > 1
    readonly property var info: Prefs.materialInfo(material)
    readonly property bool fielded: placed && !!info
    readonly property bool liquidCard: placed && material === "liquid"
    readonly property bool liveActive: liquidCard && live
    readonly property bool obsidian: !fielded && !liquidCard
    readonly property bool opaque: fielded && (info.kind === "opaque" || info.kind === "wallpaper")
    // whether the owner keeps KWin's live blur under it (obsidian fallback, Blur, Sanded glass, live user materials)
    readonly property bool blurs: obsidian || (fielded && info.kind === "live")
    readonly property var mod: g.area ? Prefs.surfaceModifiers(g.area) : ({ adaptive: false, scrim: 0, tint: "", tintAlpha: 0, frost: 0 })
    readonly property var modTint: g.area ? Prefs.modifierTint(g.area, g.pal) : ({ color: "transparent", alpha: 0 })

    // Drop shadow only under opaque / fallback surfaces: RectangularShadow fills its interior and would bleed a dark
    // box through live blur, Clear transparency, or live Liquid Glass.
    RectangularShadow {
        anchors.fill: parent
        visible: g.lift > 0.01 && (g.opaque || g.obsidian)
        radius: g.radius
        blur: 34
        spread: -6
        offset.y: 10
        color: Qt.rgba(0, 0, 0, 0.42 * g.lift)
    }

    // ---- obsidian (and Blur): a tint over KWin's blur
    Rectangle {
        anchors.fill: parent
        visible: g.obsidian
        radius: g.radius
        color: Qt.rgba(g.fill.r, g.fill.g, g.fill.b, g.fillAlpha)
    }
    Rectangle {
        visible: g.obsidian && g.sheen > 0
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 1 }
        height: Math.min(parent.height * 0.4, 96)
        radius: Math.max(0, g.radius - 1)
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(1, 1, 1, g.sheen) }
            GradientStop { position: 1; color: "transparent" }
        }
    }
    Shape {
        anchors.fill: parent
        visible: g.obsidian && g.width > 2 && g.height > 2
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "transparent"
            strokeWidth: 1
            strokeColor: "white"
            strokeGradient: LinearGradient {
                x1: 0; y1: 0; x2: g.width; y2: g.height * 0.3
                GradientStop { position: 0; color: Qt.rgba(g.rimA.r, g.rimA.g, g.rimA.b, g.rimAlpha) }
                GradientStop { position: 1; color: Qt.rgba(g.rimB.r, g.rimB.g, g.rimB.b, g.rimAlpha) }
            }
            PathRectangle {
                x: 0.5; y: 0.5
                width: Math.max(0, g.width - 1); height: Math.max(0, g.height - 1)
                radius: Math.max(0, g.radius - 0.5)
            }
        }
    }

    // ---- the field / live / transparent materials: one shader source of truth + composable local tint layer
    Loader {
        anchors.fill: parent
        active: g.fielded
        sourceComponent: Material {
            material: g.material
            pal: g.pal
            screenPos: g.screenPos
            screenSize: g.screenSize
            radius: Math.min(g.radius, Math.min(g.width, g.height) / 2)
            veil: g.veil
            tintColor: g.modTint.color
            tintAlpha: g.modTint.alpha
            sheen: g.opaque ? g.sheen : 0
            rimA: g.rimA
            rimB: g.rimB
            rimAlpha: g.rimAlpha
        }
    }

    // ---- Liquid glass (Atom's unified "glass" mode, identical across taskbar, sheets, launcher and app windows)
    Loader {
        anchors.fill: parent
        active: g.liquidCard
        sourceComponent: Item {
            id: lq
            readonly property var vals: g.pal && g.pal.values ? g.pal.values : ({})
            readonly property bool fitted: !!vals._wallFit
            // live: room around the body for the shadow the glass casts
            readonly property real pad: g.liveActive ? 72 : 0
            Image {
                id: wallTex
                visible: false
                source: g.liveActive ? "" : lq.fitted ? "file://" + lq.vals._wallFit : (g.pal && g.pal.wallpaper ? "file://" + g.pal.wallpaper : "")
                sourceSize: Qt.size(Math.ceil(g.screenSize.width), Math.ceil(g.screenSize.height))
                mipmap: true
                smooth: true
                cache: false
                asynchronous: true
            }
            LiquidGlass {
                anchors.fill: parent
                anchors.margins: -lq.pad
                visible: g.width > 2 && g.height > 2
                material: "glass"
                body: Qt.rect(lq.pad, lq.pad, g.width, g.height)
                radius: Math.min(g.radius, Math.min(g.width, g.height) / 2)
                dark: !(g.pal && g.pal.light)
                live: g.liveActive
                frost: g.mod.frost
                hueColor: g.modTint.color
                hueAlpha: g.modTint.alpha
                shadow: g.liveActive ? 2.2 * g.lift : 0
                shadowSoftness: 40
                shadowDrop: 18
                shadowFlush: 1
                backdrop: g.liveActive ? null : wallTex
                backdropRect: Qt.rect(0, 0, g.screenSize.width, g.screenSize.height)
                screenPos: Qt.point(g.screenPos.x - lq.pad, g.screenPos.y - lq.pad)
                viewport: g.screenSize
            }
        }
    }
}
