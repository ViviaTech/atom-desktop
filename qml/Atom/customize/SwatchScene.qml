import QtQuick
import QtQuick.Effects
import Atom
import Rice

// What lies behind the materials' close-ups (Swatch.qml): a piece of the screen's own wallpaper with the corner of a bright page of
// text on it (dark, in a light theme), sharp and as KWin's blur shows it. Drawn once, shared by every card.
Item {
    id: sc
    required property RicePalette pal
    property real w: 190
    property real h: 150
    readonly property Item sharp: sharpSrc
    readonly property Item blurred: blurSrc
    width: 0; height: 0
    clip: true              // (seen only through its textures)
    function update() { sharpSrc.scheduleUpdate(); blurSrc.scheduleUpdate() }
    onWChanged: Qt.callLater(sc.update)
    onHChanged: Qt.callLater(sc.update)
    Connections { target: sc.pal; function onLightChanged() { Qt.callLater(sc.update) } }

    Item {
        id: scene
        width: sc.w; height: sc.h
        clip: true
        readonly property real u: sc.w / 190
        Image {
            anchors.centerIn: parent
            width: sc.w * 2.1; height: sc.h * 1.6
            fillMode: Image.PreserveAspectCrop
            source: sc.pal.wallpaper ? "file://" + sc.pal.wallpaper : ""
            sourceSize.width: 900
            asynchronous: true
            onStatusChanged: if (status === Image.Ready) Qt.callLater(sc.update)
        }
        Rectangle {
            x: 104 * scene.u; y: 16 * scene.u
            width: 120 * scene.u; height: 170 * scene.u
            radius: 7 * scene.u
            color: sc.pal.light ? "#20222c" : "#f4f5f8"
            Rectangle { x: 12 * scene.u; y: 12 * scene.u; width: 78 * scene.u; height: 7 * scene.u; radius: height / 2; color: sc.pal.light ? "#c9ccd8" : "#3b3f4c" }
            Column {
                x: 12 * scene.u; y: 28 * scene.u
                spacing: 6.5 * scene.u
                Repeater {
                    model: 11
                    Rectangle {
                        required property int index
                        width: [70, 96, 58, 88, 74, 92][index % 6] * scene.u; height: 4.2 * scene.u; radius: height / 2
                        color: sc.pal.light ? "#9a9eae" : "#6a6f80"
                    }
                }
            }
        }
    }
    ShaderEffectSource { id: sharpSrc; sourceItem: scene; hideSource: true; live: false; smooth: true; mipmap: true }
    // (an item of its own: a texture of an item leaves out the item's layer.effect)
    MultiEffect { id: soft; width: sc.w; height: sc.h; source: sharpSrc; autoPaddingEnabled: false; blurEnabled: true; blur: 0.8; blurMax: 32 }
    ShaderEffectSource { id: blurSrc; sourceItem: soft; hideSource: true; live: false; smooth: true }
}
