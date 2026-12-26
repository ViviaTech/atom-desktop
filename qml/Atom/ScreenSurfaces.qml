import QtQuick
import Atom

// The shell's own surfaces on one screen (Shell.host() makes a set per screen, docs/taskbar/README.md R8): the sheet
// its panels morph on (SheetWindow), the on-screen keyboard (KeyboardWindow, its own surface so it can appear above
// the lock screen without exposing panels or notifications), its part of the power overlay (PowerWindow) and Game
// Keeper's game menu over a game there (GameMenu, only while that module is on), the volume and brightness pop-up
// (AnnounceWindow) and the Customize page while they're open. They belong to the screen, not to a
// bar: a screen with no bar, or with two, still has exactly one of each. (A bar's own things, such as a docked floor,
// stay with the bar.)
QtObject {
    id: surfaces
    required property string name               // the screen's name (Shell's screen list)
    property var screenObj: null                // its Qt screen, found by name (Qt makes a new one at a hotplug)
    function find() {
        const s = Array.prototype.slice.call(Qt.application.screens).find(x => x.name === surfaces.name)
        if (s && s !== surfaces.screenObj)
            surfaces.screenObj = s
    }
    Component.onCompleted: surfaces.find()
    property Connections screensWatch: Connections {
        target: Qt.application
        function onScreensChanged() { surfaces.find() }
    }
    readonly property var here: surfaces.screenObj ? [surfaces.screenObj] : []

    property Instantiator sheet: Instantiator {
        model: surfaces.here
        delegate: SheetWindow {
            required property var modelData
            screenObj: modelData
        }
    }
    // the on-screen keyboard: mapped only while shown, allowed above the lock screen
    property Instantiator keyboard: Instantiator {
        model: surfaces.here
        delegate: KeyboardWindow {
            required property var modelData
            screenObj: modelData
        }
    }
    // the power overlay: every screen blurs, the actions come up on the one it was opened from
    property Instantiator power: Instantiator {
        model: surfaces.here
        delegate: PowerWindow {
            required property var modelData
            screenObj: modelData
        }
    }
    // the ones loaded when they're opened here, and gone once they're closed with nothing left to do
    component Visitor: QtObject {
        id: visitor
        required property string kind
        required property string file           // its window, with a signal gone()
        property Component made: null
        property bool here: false
        function asked() {
            if (Shell.kind !== visitor.kind || Shell.screen !== surfaces.name)
                return
            if (!visitor.made)
                visitor.made = Qt.createComponent(Qt.resolvedUrl(visitor.file))
            if (visitor.made.status === Component.Error)
                console.warn("Atom:", visitor.kind + ":", visitor.made.errorString())
            visitor.here = true
        }
        property Connections watch: Connections {
            target: Shell
            function onKindChanged() { visitor.asked() }
            function onScreenChanged() { visitor.asked() }
        }
        property Instantiator windows: Instantiator {
            model: visitor.here ? surfaces.here : []
            delegate: visitor.made
            onObjectAdded: (index, o) => o.gone.connect(() => { visitor.here = false })
        }
    }
    property Visitor customize: Visitor { kind: "customize"; file: "customize/CustomizeWindow.qml" }
    // what just changed, for a moment (Announce; the Customize page draws it itself: KWin keeps a window that takes no keys under it)
    property bool saying: false
    property Connections said: Connections {
        target: Announce
        function onCountChanged() { if (Announce.screen === surfaces.name && !Announce.inPage) surfaces.saying = true }
    }
    property Instantiator announce: Instantiator {
        model: surfaces.saying ? surfaces.here : []
        delegate: AnnounceWindow {
            required property var modelData
            screenObj: modelData
        }
        onObjectAdded: (index, o) => o.gone.connect(() => { surfaces.saying = false })
    }
    // made only once the module is on
    property Instantiator gameMenu: Instantiator {
        model: Prefs.moduleEnabled("gamekeeper") ? surfaces.here : []
        delegate: GameMenu {
            required property var modelData
            screenObj: modelData
        }
    }
}
