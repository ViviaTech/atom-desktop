import QtQuick
import Atom
import Atom.KdeWidgets

// "Configure…" of a widget on this bar opens its settings on the Customize page, where they're Atom's rows (Atom/customize/WidgetBook.qml),
// not KDE's window. A file of its own: without Atom.KdeWidgets (no libplasma) KDE's window is what there is.
QtObject {
    id: doors
    required property Bar host
    function take(applet) { Controls.answerFor(applet) }
    function ownWindow(applet) { Controls.ownWindow(applet) }
    property Connections asks: Connections {
        target: Controls
        function onAsked(applet) { if (applet && doors.host.hasSlot(applet.id)) Shell.customize(["taskbar", String(applet.id)], doors.host.screenName, doors.host.applet.id) }
    }
}
