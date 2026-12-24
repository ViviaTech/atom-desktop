import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import Atom

// The shell's host on a KDE panel: takes no space on it and asks Atom.Shell for the shell's surfaces (the sheet, the
// power overlay, the game menu: one set per SCREEN, Shell.host()), so Atom's widgets on a panel of your own still
// open their panels. An Atom bar asks for them itself: converting a panel drops this widget. (Before 2.0 it also kept
// Panel Colorizer's parts: the islands' material, Colorizer held still under the launcher, the docked floor.)
PlasmoidItem {
    id: root
    preferredRepresentation: fullRepresentation
    fullRepresentation: Item {
        Layout.minimumWidth: 0
        Layout.preferredWidth: 0
        Layout.maximumWidth: 0
        Layout.minimumHeight: 0
        Layout.preferredHeight: 0
    }
    toolTipMainText: "Atom shell"
    Component.onCompleted: Shell.host(Plasmoid.containment?.corona)
}
