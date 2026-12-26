import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Atom.Native
import Rice

// The volume and brightness pop-up's window on one screen (AnnouncePlate, with room round it for its shadow and its way in): it takes neither the
// pointer nor the keyboard, and is there only while it's seen (ScreenSurfaces).
Window {
    id: win
    required property var screenObj
    readonly property string screenName: screenObj ? screenObj.name : ""
    signal gone()

    readonly property int room: plate.u(36)
    readonly property point at: Qt.point(plate.spot.x - room, plate.spot.y - room)          // on its screen
    readonly property size scr: screenObj ? Qt.size(screenObj.width, screenObj.height) : Qt.size(0, 0)
    screen: screenObj
    x: screenObj ? screenObj.virtualX + at.x : 0
    y: screenObj ? screenObj.virtualY + at.y : 0
    width: plate.width + 2 * room
    height: plate.height + 2 * room
    onScreenChanged: if (screenObj && screen?.name !== screenObj.name) screen = screenObj
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
    visible: true

    LayerShell.Window.scope: "utility"          // (a known scope; KWin's own "on-screen-display" stands under a fullscreen window's overlays)
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: plate.place === "side" ? LayerShell.Window.AnchorRight : plate.place === "top" ? LayerShell.Window.AnchorTop : LayerShell.Window.AnchorBottom
    LayerShell.Window.margins.bottom: plate.place === "bottom" ? win.scr.height - win.at.y - win.height : 0
    LayerShell.Window.margins.top: plate.place === "top" ? win.at.y : 0
    LayerShell.Window.margins.right: plate.place === "side" ? win.scr.width - win.at.x - win.width : 0
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: false
    LayerShell.Window.wantsToBeOnActiveScreen: false
    InputMask { window: win; shapes: [] }

    RicePalette { id: pal; output: win.screenName }
    AnnouncePlate {
        id: plate
        x: win.room; y: win.room
        screenName: win.screenName
        screenSize: win.scr
        pal: pal
        live: Shell.liveGlass(win.screenName)
        onGone: win.gone()
    }
    WindowBlur { window: win; screenName: win.screenName; shapes: plate.blurShape ? [plate.blurShape] : [] }
}
