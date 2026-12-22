import QtQuick
import QtQuick.Effects
import Atom
import Rice

// What lies behind the Materials section's pictures: the edited screen's wallpaper (`wall`), with a window full of text on
// it (`desk`), and both as KWin's blur shows them. One copy of each, shared by every picture.
Item {
    id: sc
    required property Item studio
    property string wallpaper: ""           // a file:// url
    property bool light: false
    property real w: 280                    // the pictures' size
    property real h: 158
    readonly property Item wall: wallSrc
    readonly property Item desk: deskSrc
    readonly property Item wallBlur: wallBlurSrc
    readonly property Item deskBlur: deskBlurSrc
    width: 0; height: 0
    function update() { for (const s of [wallSrc, deskSrc, wallIn, deskIn, wallBlurSrc, deskBlurSrc]) s.scheduleUpdate() }
    function soon() { Qt.callLater(sc.update) }
    onWChanged: soon()
    onHChanged: soon()
    onLightChanged: soon()

    component Wallpaper: Image {
        width: sc.w; height: sc.h
        fillMode: Image.PreserveAspectCrop
        source: sc.wallpaper
        sourceSize.width: 560
        smooth: true
        onStatusChanged: if (status === Image.Ready) sc.soon()
    }
    component Blurred: Item {
        id: bl
        property Item of: null
        default property alias input: bl.data
        width: sc.w; height: sc.h
        layer.enabled: true
        layer.effect: MultiEffect { autoPaddingEnabled: false; blurEnabled: true; blur: 0.8; blurMax: 32 }
    }
    Wallpaper { id: wallpaper }
    Item {
        id: desktop
        width: sc.w; height: sc.h
        readonly property real u: sc.w / 280
        Wallpaper { }
        Rectangle {
            x: 20 * desktop.u; y: 14 * desktop.u
            width: 172 * desktop.u; height: 132 * desktop.u
            radius: 8 * desktop.u
            color: sc.light ? "#20222c" : "#f4f5f8"         // (what's hardest to read over: the opposite of the theme)
            Column {
                x: 12 * desktop.u; y: 12 * desktop.u
                spacing: 6 * desktop.u
                Repeater {
                    model: 11
                    Rectangle {
                        required property int index
                        width: [138, 106, 122, 92, 144, 116][index % 6] * desktop.u; height: 4.5 * desktop.u; radius: height / 2
                        color: sc.light ? "#c9ccd8" : "#4a4e5c"
                    }
                }
            }
        }
    }
    ShaderEffectSource { id: wallSrc; sourceItem: wallpaper; hideSource: true; live: false; smooth: true; mipmap: true }
    ShaderEffectSource { id: deskSrc; sourceItem: desktop; hideSource: true; live: false; smooth: true; mipmap: true }
    Blurred { id: wallSoft; ShaderEffectSource { id: wallIn; anchors.fill: parent; sourceItem: wallpaper; live: false; smooth: true } }
    Blurred { id: deskSoft; ShaderEffectSource { id: deskIn; anchors.fill: parent; sourceItem: desktop; live: false; smooth: true } }
    ShaderEffectSource { id: wallBlurSrc; sourceItem: wallSoft; hideSource: true; live: false; smooth: true }
    ShaderEffectSource { id: deskBlurSrc; sourceItem: deskSoft; hideSource: true; live: false; smooth: true }
}
