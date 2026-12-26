import QtQuick
import ".."

// Under the picture on Add-ons: one from a file. What it is, and what it may do, is said before anything of it runs.
Item {
    id: tray
    required property Ui ui
    required property Here c
    required property var host
    height: zone.height
    DropZone {
        id: zone
        width: parent.width; height: tray.ui.d(170)
        ui: tray.ui
        icon: "place_item"
        name: "Drop it here"
        says: "A folder or a zip, or press to pick a file"
        line: "You see what it is first: nothing in it runs before you add it."
        takes: [".zip", ".tar.gz", ".glsl", "/"]
        onPressed: tray.host.run("addAddon")
        onFiles: paths => tray.host.run("dropAddon", paths[0])
    }
}
