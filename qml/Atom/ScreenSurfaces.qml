import QtQuick
import Atom

// The shell's own surfaces on one screen (Shell.host() makes a set per screen, docs/taskbar/README.md R8): the sheet
// its panels morph on (SheetWindow), the on-screen keyboard (KeyboardWindow, its own surface so it can appear above
// the lock screen without exposing panels or notifications), its part of the power overlay (PowerWindow) and Game
// Keeper's game menu over a game there (GameMenu, only while that module is on). They belong to the screen, not to a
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
            panels: Shell.panels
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
    // made only once the module is on
    property Instantiator gameMenu: Instantiator {
        model: Prefs.moduleEnabled("gamekeeper", Prefs.moduleEnabled("gamepad", true)) ? surfaces.here : []
        delegate: GameMenu {
            required property var modelData
            screenObj: modelData
        }
    }
}
