import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Atom

// The Customize page's window (Page.qml): one screen, over everything, with the keyboard while the page is open.
Window {
    id: win
    required property var modelData             // the Qt screen
    readonly property var screenObj: win.modelData
    signal gone()                               // closed, and the desktop is back as it was: it can go

    title: Shell.nameOf("customize")
    screen: win.screenObj
    x: win.screenObj ? win.screenObj.virtualX : 0
    y: win.screenObj ? win.screenObj.virtualY : 0
    width: win.screenObj ? win.screenObj.width : 0
    height: win.screenObj ? win.screenObj.height : 0
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint
    visible: !!page.item && page.item.there

    LayerShell.Window.scope: "utility"          // (a known scope: an unknown one makes KWin call it a normal window)
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
                             | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: page.item && page.item.wanted ? LayerShell.Window.KeyboardInteractivityExclusive
                                                                           : LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: true
    LayerShell.Window.wantsToBeOnActiveScreen: false

    // (the page goes before its window does: a window takes its contents apart while they're still bound to it)
    Loader {
        id: page
        anchors.fill: parent
        sourceComponent: Page {
            window: win
            screenName: win.screenObj ? win.screenObj.name : ""
            onGone: { page.active = false; win.gone() }
        }
    }
}
