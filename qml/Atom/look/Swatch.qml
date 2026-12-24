pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Atom
import Rice

// A material up close: the corner of a surface made of it, over a bright page of text and the wallpaper (SwatchScene), with what the
// place adds (`area`, Prefs.adds) and an icon and two lines of text on it, to see whether they read. The material's own shader draws it.
Item {
    id: sw
    required property SwatchScene scene
    required property var pal               // the screen's palette, or one with a mix's choices (Prefs.valuesWith)
    property string material: "solid"
    property string area: "taskbar"
    property real radius: 16
    readonly property real u: width / 190
    readonly property bool bar: area === "taskbar" || area === "taskbar_docked"
    readonly property var cover: Prefs.coat(area, material, pal, undefined, bar)
    readonly property var glass: Prefs.glass(area, pal, bar)
    readonly property bool liquid: material === "liquid"

    layer.enabled: true
    layer.effect: MultiEffect { maskEnabled: true; maskSource: cut; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
    Item {
        id: cut
        anchors.fill: parent
        visible: false
        layer.enabled: true
        Rectangle { anchors.fill: parent; radius: sw.radius }
    }
    ShaderEffect { anchors.fill: parent; readonly property var source: sw.scene.sharp }
    Item {
        id: pane
        x: 38 * sw.u; y: 42 * sw.u
        width: sw.width; height: sw.height
        readonly property real r: 15 * sw.u
        Frost {
            visible: !sw.liquid && Prefs.materialBlurs(sw.material)
            anchors.fill: parent
            originX: pane.x; originY: pane.y
            backdrop: sw.scene.blurred
            radius: pane.r
            tintAlpha: 0; rimAlpha: 0; sheen: 0; lift: 0
        }
        Material {
            visible: !sw.liquid
            anchors.fill: parent
            material: sw.liquid ? "solid" : sw.material
            pal: sw.pal
            // (a mesh as wide as the screen would be one flat colour here: this shows all of it)
            readonly property bool mesh: sw.material === "aurora"
            screenPos: mesh ? Qt.point(0, 0) : Qt.point(pane.x, pane.y)
            screenSize: mesh ? Qt.size(Math.max(1, sw.width - pane.x), Math.max(1, sw.height - pane.y)) : Qt.size(Math.max(1, sw.width), Math.max(1, sw.height))
            radius: pane.r
            tintColor: sw.cover.color
            tintAlpha: sw.cover.alpha
            rimA: sw.pal.primary; rimB: sw.pal.tertiary
            rimAlpha: 0.4
            sheen: 0.05
        }
        LiquidGlass {
            visible: sw.liquid
            anchors.fill: parent
            material: sw.bar ? "glass" : "card"
            radius: pane.r
            restHeight: 70 * sw.u
            dark: !sw.pal.light
            shadow: 0
            tintColor: sw.glass.color
            tintAmount: sw.glass.amount
            frost: sw.glass.frost * 0.6
            hueColor: sw.cover.color
            hueAlpha: sw.cover.alpha
            backdrop: sw.liquid ? sw.scene.sharp : null
            backdropRect: Qt.rect(0, 0, sw.width, sw.height)
            screenPos: Qt.point(pane.x, pane.y)
            viewport: Qt.size(Math.max(1, sw.width), Math.max(1, sw.height))
        }
        Rectangle { x: 14 * sw.u; y: 15 * sw.u; width: 22 * sw.u; height: width; radius: 6 * sw.u; color: sw.pal.primary }
        Rectangle { x: 45 * sw.u; y: 18 * sw.u; width: 66 * sw.u; height: 6 * sw.u; radius: height / 2; color: sw.pal.fg }
        Rectangle { x: 45 * sw.u; y: 30 * sw.u; width: 46 * sw.u; height: 4.5 * sw.u; radius: height / 2; color: sw.pal.fgDim }
    }
    Rectangle { anchors.fill: parent; radius: sw.radius; color: "transparent"; border.width: 1; border.color: C.alpha(sw.pal.fg, 0.12) }
}
