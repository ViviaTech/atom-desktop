import QtQuick
import Atom
import Atom.KdeWidgets

// "Configure…" of one of KDE's widgets on this desktop opens its settings on the Customize page, as on a taskbar (AtomBar/WidgetDoors.qml).
// A file of its own: without Atom.KdeWidgets (no libplasma) KDE's window is what there is.
QtObject {
    id: doors
    required property Item host                 // KdeWidgets
    function take(applet) { Controls.answerFor(applet) }
    property Connections asks: Connections {
        target: Controls
        function onAsked(applet) { if (applet && doors.host.box(applet.id)) Shell.customize(["desktop", "kde-" + applet.id], doors.host.screenName) }
    }
}
