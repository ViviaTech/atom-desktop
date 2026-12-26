import QtQuick
import ".."

// Under the picture on Fonts: a font from a file.
Item {
    id: tray
    required property Ui ui
    required property Here c
    required property var host
    height: zone.height
    DropZone {
        id: zone
        width: parent.width; height: tray.ui.d(150)
        ui: tray.ui
        icon: "upload_file"
        name: "Drop a font file here"
        says: "and it's installed, ready to pick"
        line: "It's installed for you alone, no password."
        takes: [".ttf", ".otf", ".ttc", ".otc"]
        onPressed: tray.host.run("addFont")
        onFiles: paths => tray.host.run("dropFont", paths)
    }
}
