import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Atom.Native
import Rice

// A docked bar's floor, kept on its screen while the islands are on another one. Shares the exact same docking
// trigger as Bar.qml (maximized window, Krohnkite tiling with ≥1 open window, or strict window overflow under the
// strip) AND renders the screen's actual taskbar material + composable `taskbar.docked` readability layer via the
// same shader source of truth (`Material` / unified `LiquidGlass` + `BlurBehind` only when the material blurs).
Window {
    id: fw
    required property var screenObj
    property real barH: 0                       // the bar's thickness: the strip it keeps
    property real barAt: 0                      // ...from this far along the screen's edge
    property real barLen: 0                     // ...this long (0 = the whole edge)
    property bool docks: true                   // the bar's style has a docked look
    property bool whole: false                  // one plate all the time (Full, Drawer)
    property int opacityMode: 0                 // PanelView: 0 Adaptive, 1 Opaque, 2 Translucent
    readonly property string screenName: screenObj ? screenObj.name : ""

    screen: screenObj
    x: screenObj ? screenObj.virtualX : 0           // keep Qt's idea of the position on this screen,
    y: screenObj ? screenObj.virtualY : 0           // or it re-homes the window to another one
    onScreenChanged: if (screenObj && screen?.name !== screenObj.name) screen = screenObj
    width: screenObj ? screenObj.width : 1
    height: Math.max(1, Math.ceil(barH))
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    visible: level > 0.001

    // a known scope (an unknown one makes KWin call it a normal window: outlined, rounded), and not "dock":
    // kwin/rice_islands takes any plasmashell dock along a screen's bottom edge for a bar, and hid this one too
    LayerShell.Window.scope: "utility"
    LayerShell.Window.layer: LayerShell.Window.LayerBottom  // over the wallpaper, under the bar and the windows
    LayerShell.Window.anchors: LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1     // in the bar's own strip
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: false
    LayerShell.Window.wantsToBeOnActiveScreen: false
    WindowRest { window: fw; resting: !fw.visible }
    InputMask { window: fw; shapes: [] }    // nothing to click: the pointer goes through

    RicePalette { id: fwPal; output: fw.screenName; live: fw.visible }
    readonly property var vals: fwPal.values || ({})
    readonly property string mat: Prefs.material(fwPal, "taskbar")
    readonly property bool liquid: fw.mat === "liquid"
    readonly property bool live: fw.liquid && Shell.liveGlass(fw.screenName)
    readonly property bool blurs: Prefs.materialBlurs(fw.mat)
    readonly property size scrSize: fw.screenObj ? Qt.size(fw.screenObj.width, fw.screenObj.height) : Qt.size(Math.max(1, fw.width), Math.max(1, fw.height))
    readonly property bool wholeEdge: fw.barLen <= 0 || fw.barLen >= fw.scrSize.width - 1
    readonly property rect piece: fw.wholeEdge ? Qt.rect(0, 0, fw.width, fw.height) : Qt.rect(fw.barAt, 0, fw.barLen, fw.height)
    readonly property point scrPos: Qt.point(fw.piece.x, Math.max(0, fw.scrSize.height - fw.height))
    readonly property var stripInfo: (fw.vals._barStrip && fw.vals._barStrip.bottom)
        || ({ busy: 0.25, lum: fwPal.light ? 0.75 : 0.12, spread: 0.08 })

    // Identical docking trigger to Bar.qml: maximized, tiling with ≥1 window, or strict overflow under the bar
    readonly property string previewState: fw.screenName !== "" && Shell.looking && Shell.pictured === fw.screenName ? Shell.barPreview : ""
    readonly property var strip: screenObj && barH > 0
        ? { x: screenObj.virtualX + piece.x, y: screenObj.virtualY + screenObj.height - barH, width: piece.width, height: barH }
        : null
    readonly property bool overflowing: !!fw.strip && Windows.overflowsBar(fw.strip, "bottom", 2)
    readonly property bool windowTouches: !!fw.strip && (Windows.maximized[fw.screenName] === true || Windows.tiled[fw.screenName] === true || fw.overflowing)
    readonly property bool touched: fw.docks && (fw.previewState === "free" ? false
        : fw.previewState === "docked" ? fw.opacityMode !== 2
        : fw.windowTouches)
    readonly property bool docked: fw.docks && (fw.previewState === "free" ? false
        : fw.previewState === "docked" ? fw.opacityMode !== 2
        : (fw.opacityMode === 1 || (fw.opacityMode === 0 && fw.windowTouches)))
    readonly property bool plateDocked: fw.whole ? fw.touched : true
    readonly property var freeLayer: Prefs.coat("taskbar", fw.mat, fwPal, fw.overflowing ? undefined : Prefs.behindStrip(fw.stripInfo, fwPal), true)
    readonly property var freeGlass: Prefs.glass("taskbar", fwPal, true)
    readonly property var dockLayer: Prefs.dockedLayer(fw.mat, fwPal, fw.stripInfo, fw.overflowing, 1)
    readonly property var dockGlass: Prefs.glass("taskbar.docked", fwPal, true)
    readonly property var plateLayer: fw.plateDocked ? fw.dockLayer : fw.freeLayer
    readonly property var plateGlass: fw.plateDocked ? fw.dockGlass : fw.freeGlass
    readonly property real plateFrost: fw.plateDocked ? fw.dockLayer.frost : 0

    readonly property bool here: Shell.barShown(screenName)         // the islands are on this screen
    readonly property bool screenBusy: Shell.holdsScreen(screenName)
    property bool busyHold: false
    Timer { id: busyRelease; interval: 320; onTriggered: fw.busyHold = false }
    onScreenBusyChanged: {
        if (screenBusy) { busyRelease.stop(); busyHold = true }
        else busyRelease.restart()
    }
    readonly property bool covered: Windows.isFullscreen(screenName) || busyHold
    readonly property bool want: fw.docked && !fw.here && !fw.covered && !!fw.screenObj && fw.barH > 0

    property real level: 0
    property bool seenHere: true
    onWantChanged: Qt.callLater(sync)
    onHereChanged: Qt.callLater(sync)
    function sync() {
        const left = seenHere && !here, came = !seenHere && here
        seenHere = here
        const to = want ? 1 : 0
        if (Shell.debug) console.warn("ATOM floor", screenName, "docked", docked, "islands here", here, "->", to)
        if (Math.abs(level - to) < 0.001 && !fade.running) return
        fade.stop()
        if (to === 1 && left) { level = 1; return }      // the bar fades out on top of an identical floor
        // under the arriving bar until it's opaque (rice_islands: fadeIn 180 ms)
        fade.wait = to === 0 && came ? 220 : 0
        fade.length = left || came ? 150 : 260          // (260: the bar's own docking morph, panel.DOCK_MS)
        fade.to = to
        fade.start()
    }
    SequentialAnimation {
        id: fade
        property int wait: 0
        property int length: 260
        property real to: 0
        PauseAnimation { duration: fade.wait }
        NumberAnimation { target: fw; property: "level"; to: fade.to; duration: fade.length; easing.type: Easing.OutCubic }
    }

    WindowBlur {
        window: fw
        screenName: fw.screenName
        part: "taskbar"
        at: Qt.point(0, fw.scrPos.y)
        shapes: fw.blurs && fw.level > 0.05 ? [{ x: fw.piece.x, y: 0, width: fw.piece.width, height: fw.height, radius: 0 }] : []
    }

    // Fallback wallpaper texture when Liquid Glass runs without KWin live glass
    Image {
        id: wallTex
        visible: false
        readonly property bool active: fw.liquid && !fw.live && fw.visible
        source: !wallTex.active ? "" : fw.vals._wallFit ? "file://" + fw.vals._wallFit : (fwPal.wallpaper ? "file://" + fwPal.wallpaper : "")
        sourceSize: Qt.size(Math.ceil(fw.scrSize.width), Math.ceil(fw.scrSize.height))
        mipmap: true
        smooth: true
        cache: false
        asynchronous: true
    }

    Item {
        x: fw.piece.x
        width: fw.piece.width
        height: fw.piece.height
        opacity: fw.level
        clip: true

        LiquidGlass {
            id: fwGlass
            visible: fw.liquid && fw.visible
            anchors.fill: parent
            readonly property real ext: Math.round(Math.min(Math.max(1, fw.width), Math.max(1, fw.height)) * 0.5)
            body: Qt.rect(-fwGlass.ext, 0, fw.piece.width + 2 * fwGlass.ext, fw.height + fwGlass.ext)
            radii: Qt.vector4d(0, 0, 0, 0)
            restHeight: fw.height
            material: "glass"
            dark: !fwPal.light
            tintColor: fw.plateGlass.color
            tintAmount: fw.plateGlass.amount
            frost: fw.plateGlass.frost + fw.plateFrost
            hueColor: fw.plateLayer.color
            hueAlpha: fw.plateLayer.alpha
            live: fw.live && visible
            backdrop: fw.live ? null : wallTex
            backdropRect: Qt.rect(0, 0, fw.scrSize.width, fw.scrSize.height)
            screenPos: fw.scrPos
            viewport: fw.scrSize
        }

        Material {
            visible: !fw.liquid && fw.visible
            anchors.fill: parent
            material: fw.mat
            pal: fwPal
            screenPos: fw.scrPos
            screenSize: fw.scrSize
            radius: -1
            veil: 0
            sheen: 0
            tintColor: fw.plateLayer.color
            tintAlpha: fw.plateLayer.alpha
        }

        // Crisp 1 px primary -> tertiary hairline matching the bar's plate (qml/AtomBar/GlassStyle.qml)
        Rectangle {
            width: parent.width; height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: C.alpha(fwPal.primary, 0.34) }
                GradientStop { position: 1; color: C.alpha(fwPal.tertiary, 0.34) }
            }
        }
    }
}
