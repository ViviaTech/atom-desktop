import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import AtomBar

// Atom's panel container (docs/taskbar/README.md): Plasma keeps the panel's window (edge, size, visibility,
// strut) and every widget; this replaces only KDE's container (org.kde.panel). Everything lives in AtomBar.Bar;
// this file only connects it to Plasma.
ContainmentItem {
    id: root
    width: 640
    height: 48

    // no Plasma Style panel background: the bar's style draws everything (Panel.qml honours this hint)
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    // ONE door (docs/taskbar/README.md decision 7): "Edit Taskbar…" opens Atom's editor, which also holds KDE's
    // Panel Settings ("Classic panel settings" there triggers the hidden action) and the widgets to add. Plasma shows
    // its actions again when the widgets get unlocked: hidden again then.
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: "Edit Taskbar…"
            icon.name: "configure"
            enabled: !root.Plasmoid.immutable
            onTriggered: Editor.edit(bar)
        }
    ]
    function hideKde() {
        for (const name of ["configure", "add widgets"]) {
            const a = root.Plasmoid.internalAction(name)
            if (a && a.visible)
                a.visible = false
        }
    }
    Connections {
        target: root.Plasmoid
        function onImmutabilityChanged() { Qt.callLater(root.hideKde) }
    }
    Component.onCompleted: Qt.callLater(root.hideKde)

    // what a "Fit content" panel asks for; a bar with something at its end or centre fills its length
    Layout.preferredWidth: bar.horizontal ? Math.ceil(bar.naturalLength) : bar.thickness
    Layout.preferredHeight: bar.horizontal ? bar.thickness : Math.ceil(bar.naturalLength)
    Layout.fillWidth: bar.fillsLength
    Layout.fillHeight: bar.fillsLength

    Bar {
        id: bar
        anchors.fill: parent
        container: root
        applet: root.Plasmoid
    }

    // a widget that takes drops itself sets this on its containment while it does (KDE's panel has the same property)
    property bool appletRequestsInhibitDnD: false

    // called by name by Plasma's scripting (a layout template's panel.widgets order)
    function reorderApplets(order) {
        bar.reorderApplets(order)
    }

    Containment.onAppletAdded: (applet, geometry) => bar.appletAdded(applet, geometry)
    Containment.onAppletRemoved: applet => bar.appletRemoved(applet)
}
