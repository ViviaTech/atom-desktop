import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import Atom

// The look deck's window (LookDeck.qml): one screen, over everything, with the keyboard while the deck is open.
Window {
    id: win
    required property var modelData             // the Qt screen
    readonly property var screenObj: win.modelData
    signal gone()                               // closed, and nothing left to do: it can go

    title: Shell.nameOf("look")
    screen: win.screenObj
    x: win.screenObj ? win.screenObj.virtualX : 0
    y: win.screenObj ? win.screenObj.virtualY : 0
    width: win.screenObj ? win.screenObj.width : 0
    height: win.screenObj ? win.screenObj.height : 0
    transientParent: null
    color: "transparent"
    flags: Qt.FramelessWindowHint
    visible: !!deck.item && (deck.item.wanted || deck.item.progress > 0)

    LayerShell.Window.scope: "utility"          // (a known scope: an unknown one makes KWin call it a normal window)
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom
                             | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: deck.item && deck.item.wanted ? LayerShell.Window.KeyboardInteractivityExclusive
                                                                           : LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: true
    LayerShell.Window.wantsToBeOnActiveScreen: false

    // (the deck goes before its window does: a window takes its contents apart while they're still bound to it)
    Loader {
        id: deck
        anchors.fill: parent
        sourceComponent: LookDeck {
            window: win
            screenName: win.screenObj ? win.screenObj.name : ""
            onGone: { deck.active = false; win.gone() }
        }
    }
}
