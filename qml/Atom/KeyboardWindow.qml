import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Atom.Native
import Rice

// One screen's on-screen keyboard surface (Keyboard): a dedicated transparent LayerOverlay window that
// never takes keyboard focus (so the text field — or the lock screen's password box — keeps it) and is
// allowed above KWin's lock screen via LockScreenOverlay (kde_lockscreen_overlay_v1). Kept separate from
// SheetWindow so panels and notifications can never appear over the lock screen, and mapped only while
// the keyboard is open (WindowRest frees its scene graph and buffers whenever it is hidden).
Window {
    id: win
    required property var screenObj
    readonly property string screenName: screenObj ? screenObj.name : ""

    screen: screenObj
    x: screenObj ? screenObj.virtualX : 0
    y: screenObj ? screenObj.virtualY : 0
    width: screenObj ? screenObj.width : 0
    height: screenObj ? screenObj.height : 0
    onScreenChanged: if (screenObj && screen?.name !== screenObj.name) screen = screenObj
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint
    visible: !!screenObj && (osk.wanted || osk.shown)
    WindowRest { window: win; resting: !win.visible }

    LayerShell.Window.scope: "atom-keyboard"
    LayerShell.Window.layer: osk.behind && Shell.kind === "customize" ? LayerShell.Window.LayerTop : LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
                             | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: false
    LayerShell.Window.wantsToBeOnActiveScreen: false

    LockScreenOverlay { id: lockOverlay; window: win }
    onVisibleChanged: if (visible && Shell.debug) console.warn("ATOM pad keyboard window shown on", screenName, "lockOverlay", lockOverlay.available)

    RicePalette { id: pal; output: win.screenName; live: win.visible }

    Keyboard {
        id: osk
        anchors.fill: parent
        pal: pal
        material: Prefs.material(pal, "keyboard")
        screenName: win.screenName
        ui: pal.uiScale
    }

    InputMask {
        window: win
        shapes: Pad.through || osk.behind ? [] : osk.shapes
    }
    // (no blur under live liquid glass: KWin draws the glass itself from what is behind)
    WindowBlur {
        window: win
        screenName: win.screenName
        part: "panels"
        shapes: osk.blurShapes
    }
}
