import QtQuick
import Atom
import AtomBar
import Rice

// The Theme page's Taskbar, on the screen being edited (or every one): its style, as pictures over that screen's
// wallpaper, with the options the style has; its size; how its GPUs show (with two or more); then what goes for all of
// them: this bar on every screen, where the islands are, whether a new screen gets a bar. What is ON a bar is arranged on
// the bar itself (Atom's taskbar editor, the heading's Edit taskbar), what it's made of lives in Materials.
Column {
    id: tc
    required property Item studio
    readonly property var lk: studio.look
    readonly property var model: studio.model
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    readonly property bool all: model.target === "all"
    readonly property bool several: model.barCount > 1
    readonly property string screenLabel: { const s = (model.screens || []).find(x => x.name === (all ? studio.screenName : model.target)); return s ? s.label : "this screen" }
    readonly property string thumb: { const s = (model.screens || []).find(x => x.name === model.barScreen); return s && s.thumb ? "file://" + s.thumb : "" }
    readonly property real cardGap: studio.cd(18)
    readonly property int cardCols: Math.max(2, Math.min(4, Math.floor((width + cardGap) / (d(245) + cardGap))))
    readonly property real cardW: Math.min(d(300), (width - cardGap * (cardCols - 1)) / cardCols)
    readonly property var options: (model.barStyle && model.barStyle.options) || []

    // its size: a row of the model (the size everywhere, or this screen's own)
    readonly property var sizeRow: studio.row("tsize")
    readonly property var size: sizeRow ? sizeRow.items[0] : null
    readonly property var auto: sizeRow && sizeRow.tools ? sizeRow.tools.find(t => t.id === "ui:auto") : null
    readonly property var own: sizeRow && sizeRow.tools ? sizeRow.tools.find(t => t.id === "ui:own") : null
    readonly property string sizeNote: {
        const base = "its popups and the desk's clocks follow it"
        if (!size || all) return base
        if (size.own) return "only on the " + (size.screenLabel || "current screen")
        return size.otherOwn && size.otherOwn.length ? base + " · " + size.otherOwn.join(", ") : base + (several ? " · on every screen" : "")
    }
    function words(v) { const s = String(v); return s.charAt(0).toUpperCase() + s.slice(1) }

    component Gap: Item { width: 1; height: tc.d(30) }
    component Below: Item { width: 1; height: tc.d(12) }

    Text {              // (a screen with KDE's panel, or none)
        visible: !tc.model.barNow
        width: tc.width
        wrapMode: Text.WordWrap
        text: tc.model.page ? "The " + tc.screenLabel + " has no Atom taskbar." : ""
        color: tc.lk.fgDim
        font.family: Tokens.font.ui; font.pixelSize: tc.d(16)
    }

    StudioCap { visible: !!tc.model.barNow; studio: tc.studio; text: "Style"; note: tc.all && tc.several ? "on every screen's taskbar" : "" }
    Below { visible: !!tc.model.barNow }
    Grid {
        visible: !!tc.model.barNow
        columns: tc.cardCols
        columnSpacing: tc.cardGap
        rowSpacing: tc.cardGap
        Repeater {
            model: tc.model.barStyles
            StudioCard {
                id: sc
                required property var modelData
                studio: tc.studio
                picW: tc.cardW; picH: tc.cardW * 152 / 286
                fkey: "bar:" + modelData.id
                name: modelData.name
                note: modelData.builtin ? "" : "yours"
                current: !!tc.model.barNow && tc.model.barNow.style === modelData.id
                desc: "<b>" + modelData.name + "</b> " + modelData.description
                act: current ? "In use" : "Use this style"
                onActivated: tc.model.setBarStyle(modelData.id)
                RoundPic {
                    studio: tc.studio
                    anchors.fill: parent
                    Rectangle { anchors.fill: parent; color: tc.lk.surfaceLowest }
                    Image {
                        anchors.fill: parent
                        source: tc.thumb
                        sourceSize: Qt.size(sc.picW * 1.4, 0)
                        fillMode: Image.PreserveAspectCrop
                        verticalAlignment: Image.AlignBottom
                        asynchronous: true
                    }
                    StyleMini { preview: sc.modelData.preview; pal: tc.lk; unit: sc.picW / 140 }
                    Rectangle {
                        anchors.fill: parent; radius: tc.d(14); color: "transparent"
                        border.width: tc.d(1); border.color: Qt.rgba(1, 1, 1, tc.lk.light ? 0.30 : 0.14)
                    }
                }
            }
        }
    }
    Repeater {          // the options of the style in use
        model: tc.model.barNow ? tc.options.length : 0
        Column {
            id: opt
            required property int index
            readonly property var o: tc.options[index] || ({})
            readonly property var now: tc.model.barOption(o)
            readonly property var choices: o.type === "bool" ? [true, false] : o.values || []
            width: tc.width
            Gap { height: tc.d(24) }
            StudioCap { studio: tc.studio; text: opt.o.label || opt.o.key || "" }
            Below { }
            Flow {
                visible: opt.o.type !== "number"
                width: tc.width
                spacing: tc.studio.cd(14)
                Repeater {
                    model: opt.o.type === "number" ? 0 : opt.choices.length
                    StudioChip {
                        required property int index
                        readonly property var v: opt.choices[index]
                        studio: tc.studio
                        fkey: "bo:" + opt.o.key + ":" + v
                        text: opt.o.type === "bool" ? (v ? "On" : "Off") : tc.words(v)
                        chosen: opt.now === v
                        act: "Use this"
                        desc: "<b>" + (opt.o.label || opt.o.key) + ": " + text + "</b> " + (tc.model.barStyle ? "for the style " + tc.model.barStyle.name : "")
                        onActivated: tc.model.setBarOption(opt.o.key, v)
                    }
                }
            }
            StudioSlider {
                visible: opt.o.type === "number"
                studio: tc.studio
                width: Math.min(tc.d(960), tc.width)
                fkey: "bo:" + opt.o.key
                value: Number(opt.now) || 0
                min: opt.o.min ?? 0; max: opt.o.max ?? 100; step: opt.o.step ?? 1
                def: Number(opt.o.default) || 0
                fmt: v => v + (opt.o.unit ? " " + opt.o.unit : "")
                defLabel: "Default"
                desc: "<b>" + (opt.o.label || opt.o.key) + "</b> Left and right to change it."
                onCommit: v => tc.model.setBarOption(opt.o.key, v)
            }
        }
    }

    Gap { }
    StudioCap { studio: tc.studio; text: "Size"; note: tc.sizeNote }
    Below { }
    Flow {
        width: tc.width
        spacing: tc.studio.cd(14)
        StudioSlider {
            visible: !!tc.size
            width: Math.min(tc.d(810), tc.width >= tc.d(1060) ? tc.width - tc.d(260) : tc.width)
            studio: tc.studio
            fkey: "sl:tsize"
            value: tc.model.tsizeValue
            min: tc.size ? tc.size.min : 0.6; max: tc.size ? tc.size.max : 2.0; step: tc.size ? tc.size.step : 0.05
            def: tc.size ? tc.size.def : 1
            defLabel: tc.size ? tc.size.defLabel : "Standard"
            desc: "<b>Taskbar size</b> " + (tc.size ? tc.size.desc : "") + " Left and right to change it."
            onCommit: v => tc.studio.slide(tc.size, v)
        }
        StudioToggle {
            visible: !!tc.own && !tc.all && tc.several
            studio: tc.studio
            fkey: "tg:uiown"
            text: "Its own size"
            chosen: !!(tc.own && tc.own.on)
            desc: "<b>Its own size</b> " + (chosen ? "On: only the " + tc.screenLabel + " uses this size." : "Off: the " + tc.screenLabel + " follows the size of every screen.")
            onActivated: tc.model.tool("ui:own")
        }
        StudioToggle {
            visible: !!(tc.auto && !(tc.own && tc.own.on))
            studio: tc.studio
            fkey: "tg:uiauto"
            text: "Automatic"
            chosen: !!(tc.auto && tc.auto.on)
            desc: "<b>Automatic</b> " + (chosen ? "On: each screen at its standard size × this." : "Off: this size on every screen.")
            onActivated: tc.model.tool("ui:auto")
        }
    }

    Column {            // (a machine with one GPU has nothing to choose)
        visible: tc.model.gpuCount > 1
        width: tc.width
        Gap { }
        StudioCap { studio: tc.studio; text: "GPU rings"; note: "how the system rings show this machine's " + tc.model.gpuCount + " GPUs" }
        Below { }
        Flow {
            width: tc.width
            spacing: tc.studio.cd(14)
            Repeater {
                model: tc.model.gpuRings
                StudioChip {
                    required property var modelData
                    studio: tc.studio
                    fkey: "gr:" + modelData.mode
                    icon: modelData.icon
                    text: modelData.name
                    chosen: tc.model.gpuRingsValue === modelData.mode
                    act: "Use this"
                    desc: "<b>GPU rings: " + modelData.name + "</b> " + modelData.desc
                    onActivated: tc.model.setGpuRings(modelData.mode)
                }
            }
        }
    }

    Gap { }
    StudioCap { studio: tc.studio; text: "Every screen" }
    Below { }
    Flow {
        width: tc.width
        spacing: tc.studio.cd(14)
        StudioToggle {
            visible: tc.several
            studio: tc.studio
            fkey: "tg:barfollow"
            text: "Follow the pointer"
            chosen: tc.model.barFollow
            desc: "<b>Follow the pointer</b> " + (chosen ? "On: one set of islands, on the screen you're using." : "Off: every screen shows its islands.")
            onActivated: tc.model.setBarFollow(!chosen)
        }
        StudioToggle {
            studio: tc.studio
            fkey: "tg:barnew"
            text: "A bar on new screens"
            chosen: tc.model.barNewScreens
            desc: "<b>A bar on new screens</b> " + (chosen ? "On: a screen you plug in gets a taskbar like the main one's." : "Off: a screen you plug in gets none.")
            onActivated: tc.model.setBarNewScreens(!chosen)
        }
        StudioChip {    // (two presses: it rearranges the other screens' bars)
            id: copyChip
            property bool armed: false
            visible: tc.several && !tc.all && !!tc.model.barNow
            studio: tc.studio
            fkey: "bar:copy"
            icon: armed ? "done_all" : "content_copy"
            text: armed ? "Press again to copy it" : "Copy to every screen"
            act: "Copy it"
            desc: "<b>Copy to every screen</b> The " + tc.screenLabel + "'s taskbar on the others too: its widgets, style and settings. Each keeps its own size."
            onActivated: {
                if (!armed) { armed = true; disarm.restart(); return }
                armed = false
                tc.model.copyBar()
                tc.studio.say("Copied to every screen")
            }
            onFocusedChanged: if (!focused) armed = false
            Timer { id: disarm; interval: 4000; onTriggered: copyChip.armed = false }
        }
    }
}
