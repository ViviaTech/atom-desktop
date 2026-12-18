import QtQuick
import QtQuick.Window

// A drag source for nested tests: what Plasma's widget explorer drags (the widget's plugin id as
// text/x-plasmoidservicename), from a square in the middle of a small window ("widget source"). Pass the plugin
// id as the first argument after "--".
Window {
    id: win
    visible: true; width: 300; height: 300; title: "widget source"; color: "#203040"
    readonly property string plugin: Qt.application.arguments[Qt.application.arguments.length - 1]
    Rectangle {
        id: chip
        x: 100; y: 100; width: 100; height: 100; color: "#7aa2f7"
        Drag.active: grab.drag.active
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction
        Drag.mimeData: ({ "text/x-plasmoidservicename": win.plugin })
        Drag.onDragFinished: dropAction => console.warn("ATOM-TEST drag finished", dropAction)
        MouseArea { id: grab; anchors.fill: parent; drag.target: chip }
    }
}
