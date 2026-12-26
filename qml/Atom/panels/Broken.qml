import QtQuick
import QtQuick.Layouts
import Atom
import Rice

// In place of a panel whose file can't be used (Sheet.qml): it says so, and what brings it.
SheetPanel {
    id: broken
    readonly property var thing: Shell.panels[kind] || null
    readonly property var addon: thing && thing.addon ? Things.addon(thing.addon) : null
    title: Shell.nameOf(kind)
    Text {
        Layout.fillWidth: true
        Layout.margins: broken.u(4)
        text: "It couldn't be opened: something in it is broken." + (broken.addon && !broken.addon.own ? "\nIt comes with " + broken.addon.name + ", by " + broken.addon.by + "." : "")
        wrapMode: Text.WordWrap
        color: broken.pal.fgDim
        font.family: Tokens.font.ui
        font.pixelSize: broken.u(13)
    }
}
