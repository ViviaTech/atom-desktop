pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice

// A small picture of one of a screen's surfaces (`area`: taskbar, taskbar_docked, launcher, sheets, windows, keyboard) made
// of `material`, over that screen's wallpaper, with what the place adds (Prefs.adds): the Theme page's Materials draws
// its places and its materials with it. The real shaders draw it, so it changes as the settings do. Behind the ones
// that open over your windows is a window full of text: whether it shows through, and whether text still reads over it, is
// what there is to see.
Item {
    id: pp
    required property Item studio
    required property Item scenes           // Scenes: what lies behind (its sharp and blurred textures)
    property string area: "taskbar"
    property string material: "solid"
    property var pal: null                  // the palette of the screen it's on
    property bool animate: false
    readonly property real u: width / 280
    readonly property bool overWindow: area === "sheets" || area === "windows" || area === "keyboard" || area === "taskbar_docked"
    readonly property Item sharp: overWindow ? scenes.desk : scenes.wall
    readonly property Item blurred: overWindow ? scenes.deskBlur : scenes.wallBlur
    readonly property bool bar: area === "taskbar" || area === "taskbar_docked"
    readonly property var strip: pal && pal.values && pal.values._barStrip ? pal.values._barStrip.bottom : null
    readonly property var cover: area === "taskbar" ? Prefs.coat("taskbar", material, pal, Prefs.behindStrip(strip, pal), true)
                               : area === "taskbar_docked" ? Prefs.dockedLayer(material, pal, strip, true, 1)
                               : area === "launcher" ? Prefs.coat("launcher", material, pal, pal ? pal.surfaceLowest : "#000000")
                               : Prefs.coat(area, material, pal)
    readonly property var glass: Prefs.glass(area, pal, bar)
    readonly property color ink: pal ? pal.fg : "#ffffff"
    readonly property color dim: pal ? pal.fgDim : "#c0c0c0"

    // one surface of it: the body may go on past the picture's edge (its rounded corners show only where it doesn't)
    component Body: Item {
        id: b
        property real radius: 0
        Frost {
            visible: pp.material !== "liquid" && Prefs.materialBlurs(pp.material)
            anchors.fill: parent
            originX: b.x; originY: b.y
            backdrop: pp.blurred
            radius: b.radius
            tintAlpha: 0; rimAlpha: 0; sheen: 0; lift: 0
        }
        Material {
            visible: pp.material !== "liquid"
            anchors.fill: parent
            animate: pp.animate
            material: pp.material
            pal: pp.pal
            screenPos: Qt.point(b.x, b.y)
            screenSize: Qt.size(Math.max(1, pp.width), Math.max(1, pp.height))
            radius: b.radius > 0 ? b.radius : -1
            tintColor: pp.cover.color
            tintAlpha: pp.cover.alpha
            rimA: pp.pal ? pp.pal.primary : "#ffffff"; rimB: pp.pal ? pp.pal.tertiary : "#ffffff"
            rimAlpha: b.radius > 0 ? 0.35 : 0
        }
        LiquidGlass {
            visible: pp.material === "liquid"
            anchors.fill: parent
            material: pp.bar ? "glass" : "card"
            radius: b.radius
            restHeight: Math.min(b.height, 60 * pp.u)
            dark: !(pp.pal && pp.pal.light)
            shadow: 0
            tintColor: pp.glass.color
            tintAmount: pp.glass.amount
            frost: (pp.glass.frost + (pp.cover.frost || 0)) * 0.5
            hueColor: pp.cover.color
            hueAlpha: pp.cover.alpha
            backdrop: pp.material === "liquid" ? pp.sharp : null
            backdropRect: Qt.rect(0, 0, pp.width, pp.height)
            screenPos: Qt.point(b.x, b.y)
            viewport: Qt.size(Math.max(1, pp.width), Math.max(1, pp.height))
        }
    }
    component Line: Rectangle { height: 5 * pp.u; radius: height / 2; color: pp.ink }
    component Dot: Rectangle { width: 13 * pp.u; height: width; radius: width * 0.3; color: C.alpha(pp.ink, 0.8) }

    ShaderEffect { anchors.fill: parent; readonly property var source: pp.sharp }

    Loader {
        anchors.fill: parent
        sourceComponent: pp.area === "taskbar" ? restingC : pp.area === "taskbar_docked" ? dockedC : pp.area === "launcher" ? launcherC
                       : pp.area === "sheets" ? sheetC : pp.area === "windows" ? windowC : keyboardC
    }

    readonly property real barH: 46 * u      // (bigger than life: what it's made of is what there is to see)
    // the taskbar at rest: the launcher's corner, the apps, the clock's corner, each an island on the edge
    Component {
        id: restingC
        Item {
            readonly property real r: 12 * pp.u
            readonly property real lip: height - pp.barH
            Rectangle { x: -parent.r; y: parent.lip; width: 50 * pp.u + parent.r; height: pp.barH + parent.r; radius: parent.r; color: pp.pal ? pp.pal.primary : "#7aa2f7" }
            Body { x: 68 * pp.u; y: parent.lip; width: 116 * pp.u; height: pp.barH + parent.r; radius: parent.r }
            Body { x: 202 * pp.u; y: parent.lip; width: 78 * pp.u + parent.r; height: pp.barH + parent.r; radius: parent.r }
            Loader { y: parent.lip; width: parent.width; height: pp.barH; sourceComponent: iconsC }
        }
    }
    // ...and docked, under a window
    Component {
        id: dockedC
        Item {
            Body { x: -20 * pp.u; y: parent.height - pp.barH; width: parent.width + 40 * pp.u; height: pp.barH + 20 * pp.u }
            Rectangle { y: parent.height - pp.barH; width: 50 * pp.u; height: pp.barH; color: pp.pal ? pp.pal.primary : "#7aa2f7" }
            Loader { y: parent.height - pp.barH; width: parent.width; height: pp.barH; sourceComponent: iconsC }
        }
    }
    Component {
        id: iconsC
        Item {
            Dot { x: 16 * pp.u; width: 18 * pp.u; anchors.verticalCenter: parent.verticalCenter; color: pp.pal ? pp.pal.primaryInk : "#000000" }
            Row {
                x: 82 * pp.u; anchors.verticalCenter: parent.verticalCenter
                spacing: 9 * pp.u
                Repeater { model: 4; Dot { width: 15.5 * pp.u } }
            }
            Row {
                x: 216 * pp.u; anchors.verticalCenter: parent.verticalCenter
                spacing: 6 * pp.u
                Line { width: 28 * pp.u; height: 6 * pp.u }
                Line { width: 16 * pp.u; height: 6 * pp.u; color: pp.dim }
            }
        }
    }
    Component {
        id: launcherC
        Item {
            Body { width: parent.width; height: parent.height }
            Line { x: 26 * pp.u; y: 66 * pp.u; width: 78 * pp.u; height: 10 * pp.u }
            Line { x: 26 * pp.u; y: 84 * pp.u; width: 48 * pp.u; color: pp.dim }
            Rectangle {
                x: 158 * pp.u; y: (parent.height - height) / 2
                width: 92 * pp.u; height: width; radius: width / 2
                color: "transparent"; border.width: 1.2 * pp.u; border.color: C.alpha(pp.ink, 0.4)
                Rectangle { anchors.centerIn: parent; width: 32 * pp.u; height: width; radius: width / 2; color: pp.pal ? pp.pal.primary : "#7aa2f7" }
                Repeater {
                    model: 6
                    Dot { required property int index; readonly property real a: index * Math.PI / 3 + 0.3
                          x: (46 + 46 * Math.cos(a)) * pp.u - width / 2; y: (46 + 46 * Math.sin(a)) * pp.u - height / 2; color: C.alpha(pp.ink, 0.95) }
                }
            }
        }
    }
    Component {
        id: sheetC
        Item {
            Body { x: 140 * pp.u; y: 30 * pp.u; width: 116 * pp.u; height: parent.height - y + 16 * pp.u; radius: 13 * pp.u }
            Column {
                x: 154 * pp.u; y: 45 * pp.u
                spacing: 11 * pp.u
                Line { width: 46 * pp.u; height: 7 * pp.u }
                Repeater {
                    model: 3
                    Row {
                        id: sheetRow
                        required property int index
                        spacing: 8 * pp.u
                        Dot { width: 15 * pp.u; color: sheetRow.index === 0 && pp.pal ? pp.pal.primary : C.alpha(pp.ink, 0.28) }
                        Line { anchors.verticalCenter: parent.verticalCenter; width: (62 - sheetRow.index * 10) * pp.u; color: sheetRow.index === 0 ? pp.ink : pp.dim }
                    }
                }
            }
        }
    }
    Component {
        id: windowC
        Item {
            Body { x: 96 * pp.u; y: 34 * pp.u; width: 158 * pp.u; height: 100 * pp.u; radius: 11 * pp.u }
            Column {
                x: 111 * pp.u; y: 48 * pp.u
                spacing: 10 * pp.u
                Line { width: 58 * pp.u; height: 7 * pp.u }
                Repeater { model: 4; Line { required property int index; width: [118, 100, 110, 72][index] * pp.u; color: pp.dim } }
            }
        }
    }
    Component {
        id: keyboardC
        Item {
            id: kbp
            readonly property var keys: Prefs.keys(pp.pal)
            readonly property var rects: {
                const out = [], u = pp.u, size = 17.6 * u, gap = 3.4 * u
                const rows = [[10, 0], [10, 0], [10, 0], [0, 1]]
                for (let r = 0; r < 3; r++) for (let c = 0; c < 10; c++) out.push({ x: 41 * u + c * (size + gap), y: 58 * u + r * (size + gap), width: size, height: size, radius: 4 * u, special: r === 2 && (c === 0 || c === 9) })
                const y = 58 * u + 3 * (size + gap)
                out.push({ x: 41 * u, y: y, width: 2 * size + gap, height: size, radius: 4 * u, special: true })
                out.push({ x: 41 * u + 2 * (size + gap), y: y, width: 6 * size + 5 * gap, height: size, radius: 4 * u })
                out.push({ x: 41 * u + 8 * (size + gap), y: y, width: 2 * size + gap, height: size, radius: 4 * u, enter: true })
                return out
            }
            Body { x: 32 * pp.u; y: 48 * pp.u; width: 224 * pp.u; height: 101 * pp.u; radius: 12 * pp.u }
            Loader {
                anchors.fill: parent
                active: kbp.keys.material !== ""
                sourceComponent: KeyField { rects: kbp.rects; material: kbp.keys.material; pal: pp.pal; screenSize: Qt.size(Math.max(1, pp.width), Math.max(1, pp.height)) }
            }
            Repeater {
                model: kbp.rects
                Rectangle {
                    id: keycap
                    required property var modelData
                    x: modelData.x; y: modelData.y; width: modelData.width; height: modelData.height; radius: modelData.radius
                    color: modelData.enter ? (pp.pal ? pp.pal.primary : "#7aa2f7") : C.alpha(kbp.keys.color, kbp.keys.alpha * (modelData.special ? 0.55 : 1))
                    border.width: Math.max(1, 0.8 * pp.u); border.color: C.alpha(pp.pal ? pp.pal.edge : "#ffffff", modelData.enter ? 0 : kbp.keys.outline)
                    Rectangle {
                        anchors.centerIn: parent
                        width: Math.min(parent.width * 0.34, 7 * pp.u); height: 5 * pp.u; radius: height / 2
                        color: keycap.modelData.enter ? (pp.pal ? pp.pal.primaryInk : "#000000") : kbp.keys.ink
                    }
                }
            }
        }
    }
}
