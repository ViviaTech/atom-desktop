import QtQuick
import Atom
import Rice

// The Theme page's Launcher (every screen): its style (a picture of each; picking the other closes this one and opens
// it), its size and its selector (the focus's highlight, Atom Settings' too: each card runs that style on three tiles).
Column {
    id: lc
    required property Item studio
    readonly property var lk: studio.look
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    readonly property real styleGap: studio.cd(18)
    readonly property real styleW: Math.min(lc.d(330), (lc.width - styleGap) / 2)
    readonly property real styleH: styleW * 178 / 330
    readonly property real bdGap: studio.cd(18)
    readonly property int bdCols: Math.max(2, Math.min(4, Math.floor((lc.width + bdGap) / (lc.d(245) + bdGap))))
    readonly property real bdCardW: Math.min(lc.d(300), (lc.width - bdGap * (bdCols - 1)) / bdCols)
    readonly property real bdCardH: bdCardW * 152 / 286
    readonly property var styles: (studio.row("lstyle") || { items: [] }).items
    readonly property var size: ((studio.row("lsize") || { items: [] }).items || [])[0] || null
    readonly property var selectors: (studio.row("selector") || { items: [] }).items

    StudioCap { studio: lc.studio; text: "Style"; note: "picking the other opens it at once" }
    Item { width: 1; height: lc.d(12) }
    Row {
        spacing: lc.styleGap
        Repeater {
            model: lc.styles
            StudioCard {
                id: sc
                required property var modelData
                readonly property bool atom: modelData.style === "atom"
                function sd(px) { return px * sc.picW / 330 }
                studio: lc.studio
                picW: lc.styleW; picH: lc.styleH
                fkey: "ls:" + modelData.style
                name: modelData.name
                current: !!modelData.current
                desc: "<b>" + modelData.name + "</b> " + modelData.desc
                act: modelData.current ? "In use" : "Switch to it"
                onActivated: lc.studio.model.apply(modelData)
                RoundPic {
                    studio: lc.studio
                    anchors.fill: parent
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0; color: C.mix(lc.lk.surfaceHigh, lc.lk.primary, 0.10) }
                            GradientStop { position: 1; color: lc.lk.surfaceLowest }
                        }
                    }
                    Item {      // Simplified: a hero over rows of tiles
                        visible: !sc.atom
                        anchors.fill: parent
                        Rectangle { x: sc.sd(20); y: sc.sd(24); width: sc.sd(52); height: sc.sd(6); radius: sc.sd(3); color: lc.lk.fg; opacity: 0.4 }
                        Rectangle { x: sc.sd(20); y: sc.sd(38); width: sc.sd(94); height: sc.sd(14); radius: sc.sd(4); color: lc.lk.fg; opacity: 0.8 }
                        Repeater {
                            model: 12
                            Rectangle {
                                required property int index
                                x: sc.sd(20) + (index % 6) * sc.sd(50); y: sc.sd(80) + Math.floor(index / 6) * sc.sd(42)
                                width: sc.sd(42); height: sc.sd(32); radius: sc.sd(7)
                                color: index % 6 === 0 ? lc.lk.primary : C.alpha(lc.lk.fg, 0.18)
                            }
                        }
                    }
                    Item {      // Atom's: rings round a core
                        visible: sc.atom
                        anchors.fill: parent
                        Rectangle { x: sc.sd(20); y: sc.sd(76); width: sc.sd(98); height: sc.sd(16); radius: sc.sd(4); color: lc.lk.fg; opacity: 0.8 }
                        Rectangle { x: sc.sd(20); y: sc.sd(100); width: sc.sd(62); height: sc.sd(7); radius: sc.sd(3.5); color: lc.lk.fgDim; opacity: 0.5 }
                        Item {
                            x: parent.width - sc.sd(176); y: sc.sd(10); width: sc.sd(158); height: width
                            Repeater {
                                model: [31, 49, 67]
                                Rectangle {
                                    required property var modelData
                                    required property int index
                                    anchors.centerIn: parent
                                    width: sc.sd(2 * modelData); height: width; radius: width / 2
                                    color: "transparent"; border.width: sc.sd(1.4); border.color: C.alpha(lc.lk.fg, 0.5 - index * 0.12)
                                }
                            }
                            Rectangle { anchors.centerIn: parent; width: sc.sd(38); height: width; radius: width / 2; color: lc.lk.primary; opacity: 0.88 }
                            Repeater {
                                model: [[48, 79], [110, 79], [79, 30], [32, 59], [125, 102], [79, 146]]
                                Rectangle { required property var modelData; x: sc.sd(modelData[0] - 5.5); y: sc.sd(modelData[1] - 5.5); width: sc.sd(11); height: width; radius: width / 2; color: lc.lk.fg; opacity: 0.72 }
                            }
                        }
                    }
                }
            }
        }
    }
    Item { width: 1; height: lc.d(28) }
    StudioCap { studio: lc.studio; text: "Size"; note: "on each screen's standard size" }
    Item { width: 1; height: lc.d(12) }
    StudioSlider {
        visible: !!lc.size
        studio: lc.studio
        freezesStudio: true
        width: Math.min(lc.d(960), lc.width)
        fkey: "sl:lsize"
        value: lc.studio.model.lsizeValue
        min: lc.size ? lc.size.min : 0.6; max: lc.size ? lc.size.max : 2.0; step: lc.size ? lc.size.step : 0.05
        def: lc.size ? lc.size.def : 1
        defLabel: "Standard"
        desc: "<b>Launcher size</b> This launcher and its pages on every screen. Left and right to change it."
        onCommit: v => lc.studio.slide(lc.size, v)
    }
    Item { width: 1; height: lc.d(28) }
    StudioCap { studio: lc.studio; text: "Selector"; note: "the focus's highlight · the launcher & Atom Settings" }
    Item { width: 1; height: lc.d(12) }
    Grid {
        columns: lc.bdCols
        columnSpacing: lc.bdGap
        rowSpacing: lc.bdGap
        Repeater {
            model: lc.selectors
            StudioCard {
                id: selc
                required property var modelData
                studio: lc.studio
                picW: lc.bdCardW; picH: lc.bdCardH
                fkey: "sel:" + modelData.style
                name: modelData.name
                note: modelData.user ? "yours" : ""
                current: !!modelData.current
                desc: "<b>" + modelData.name + "</b> " + modelData.desc
                act: modelData.current ? "In use" : "Use this selector"
                onActivated: lc.studio.model.apply(modelData)
                RoundPic {
                    studio: lc.studio
                    anchors.fill: parent
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0; color: C.mix(lc.lk.surfaceHigh, lc.lk.primary, 0.10) }
                            GradientStop { position: 1; color: lc.lk.surfaceLowest }
                        }
                    }
                    Item {          // three tiles, and this style's own selector walking them
                        id: demo
                        anchors.fill: parent
                        readonly property real u: selc.picW / 286
                        readonly property real tw: u * 68
                        readonly property real th: u * 44
                        readonly property real gap: u * 18
                        readonly property real x0: (width - 3 * tw - 2 * gap) / 2
                        readonly property real y0: (height - th) / 2
                        property int at: 0
                        function place(how) {
                            const g = u * 4
                            demoSel.place({ x: x0 + at * (tw + gap) - g, y: y0 - g, w: tw + 2 * g, h: th + 2 * g, radius: u * 9 + g }, how, demo, at, true)
                        }
                        onAtChanged: place("key")
                        onWidthChanged: placeSoon.restart()
                        Timer { id: placeSoon; interval: 0; onTriggered: demo.place("jump") }
                        Component.onCompleted: placeSoon.restart()
                        Timer {         // (only while the launcher is open)
                            interval: 1300; repeat: true
                            running: Shell.kind === "launcher" && selc.visible
                            onTriggered: demo.at = (demo.at + 1) % 3
                        }
                        Selector { id: demoSel; style: selc.modelData.style; unit: demo.u }
                        SelectorLayer {
                            selector: demoSel
                            anchors.fill: parent
                            part: "glow"
                            glow: C.alpha(lc.lk.primary, 0.5); blur: demo.u * 14; spread: demo.u * 1.5
                        }
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                x: demo.x0 + index * (demo.tw + demo.gap); y: demo.y0
                                width: demo.tw; height: demo.th; radius: demo.u * 9
                                color: C.mix(lc.lk.surfaceHigh, index === 1 ? lc.lk.primary : lc.lk.tertiary, lc.lk.light ? 0.22 : 0.30)
                                Rectangle { x: demo.u * 9; y: parent.height - demo.u * 13; width: parent.width * 0.42; height: demo.u * 4; radius: height / 2; color: C.alpha(lc.lk.fg, 0.45) }
                            }
                        }
                        SelectorLayer {
                            selector: demoSel
                            anchors.fill: parent
                            part: "ring"
                            ink: lc.lk.fg; line: Math.max(1.5, demo.u * 2)
                        }
                    }
                    Rectangle {
                        anchors.fill: parent; radius: lc.d(14); color: "transparent"
                        border.width: lc.d(1); border.color: Qt.rgba(1, 1, 1, lc.lk.light ? 0.30 : 0.14)
                    }
                }
            }
        }
    }
}
