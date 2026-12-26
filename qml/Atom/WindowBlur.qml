import QtQuick
import Atom.Native

// KWin's blur behind part of one of the shell's own windows: `shapes`, in that window's measure (Atom.Native BlurBehind). A picture of a
// window hasn't got what KWin puts behind it: while the Customize page shows this screen (Shell.posed, Shell.pictured), it's told the shapes too, and
// draws the blur under its picture of that layer (`part`).
BlurBehind {
    id: blur
    property string screenName: ""
    property string part: ""                    // "taskbar", "launcher", "panels" (customize/stage.js); "": never in the picture
    property point at: Qt.point(0, 0)           // where the window is on its screen

    readonly property bool told: blur.part !== "" && blur.screenName !== "" && (Shell.posed === blur.screenName || Shell.pictured === blur.screenName || Shell.looking && Shell.screen === blur.screenName)
    readonly property var where: !blur.told || !blur.enabled ? [] : Array.prototype.slice.call(blur.shapes || [])
        .map(s => ({ x: s.x + blur.at.x, y: s.y + blur.at.y, width: s.width, height: s.height, radius: s.radius || 0 }))
    onWhereChanged: Shell.setBlur(blur, blur.part, blur.where, blur.screenName)
    Component.onDestruction: Shell.setBlur(blur, "", [])
}
