import QtQuick
import QtCore
import Qt.labs.folderlistmodel
import Atom

// What the button shows. The taskbar draws it: say what you know, leave the rest (qml/Atom/BarButton.qml has all of it).
// A button that only opens a panel or runs a program needs no file: "panel" or "run" in addon.json.
BarButton {
    id: b
    readonly property url folder: StandardPaths.writableLocation(StandardPaths.DownloadLocation)
    property double seen: Date.now()                    // when you last looked
    readonly property bool fresh: files.count > 0 && files.get(0, "fileModified") > seen

    lit: files.count > 0
    news: fresh && Prefs.moduleOpt("you.downloads", "dot")
    tip: files.count === 0 ? "Nothing in it" : "The last one: " + files.get(0, "fileName")
    onClicked: { b.seen = Date.now(); if (!b.dry) Qt.openUrlExternally(b.folder) }

    FolderListModel { id: files; folder: b.folder; showDirs: true; sortField: FolderListModel.Time }
}
