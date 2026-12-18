import QtQuick
import Atom
import Rice

// The Theme page's Desktop (every screen): the top bar's size and the taskbar's (Automatic: each screen at its
// standard size times this; off: this size on every screen), the taskbar's GPU rings (only with two GPUs or more:
// the busiest one's, or one per GPU), the desk clock's backing (Off, When needed, Always: a soft frost behind its
// text), its date (Automatic, Short, Full, Hidden) and its depth effect (the wallpaper's foreground in front of the time;
// off by default: turning it on downloads a model and its runtime once, shown here as it goes). What the islands
// are made of lives in Materials.
Column {
    id: dc
    required property Item studio
    readonly property var lk: studio.look
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    readonly property var topSize: ((studio.row("top") || { items: [] }).items || [])[0] || null
    readonly property var tsizeRow: studio.row("tsize")
    readonly property var tsize: tsizeRow ? tsizeRow.items[0] : null
    readonly property var auto: tsizeRow && tsizeRow.tools ? tsizeRow.tools.find(t => t.id === "ui:auto") : null
    readonly property var own: tsizeRow && tsizeRow.tools ? tsizeRow.tools.find(t => t.id === "ui:own") : null
    // the depth effect: what turning it on costs, then what its job is doing
    readonly property var depthInfo: studio.model.depthInfo
    readonly property var depthJob: studio.model.depthStatus
    readonly property string depthSize: depthInfo ? (depthInfo.modelMB + depthInfo.runtimeMB) + " MB" : "about 80 MB"
    readonly property bool depthBusy: !!(depthJob && (depthJob.state === "setup" || depthJob.state === "working"))
    readonly property string depthLine: {
        const j = depthJob
        if (!studio.model.depthOn)
            return depthInfo && depthInfo.installed ? "Off · its model is already here" : "Off · turning it on downloads " + depthSize + " once"
        if (j && j.state === "setup" && j.step === "model")
            return "Downloading the depth model · " + Math.round((j.done || 0) / 1e6) + " of " + Math.round((j.total || 0) / 1e6) + " MB"
        if (j && j.state === "setup") return "Installing its runtime (" + (depthInfo ? depthInfo.runtimeMB : 51) + " MB) · this takes a minute"
        if (j && j.state === "working") return "Finding what stands in front, on each screen's wallpaper"
        if (j && j.state === "error") return "Couldn't finish: " + (j.message || "unknown error") + " · turn it off and on to try again"
        return "On · where the wallpaper has room for it; elsewhere the clock stays as it was"
    }
    readonly property string tsizeNote: {
        if (!tsize) return "its popups and the desk's clocks follow it"
        if (tsize.own) return "only on the " + (tsize.screenLabel || "current screen") + " · turn off This screen to follow every screen"
        if (tsize.otherOwn && tsize.otherOwn.length) return "its popups and the desk's clocks follow it · " + tsize.otherOwn.join(", ")
        return "its popups and the desk's clocks follow it"
    }

    StudioCap { studio: dc.studio; text: "Top bar size"; note: "the band at the top of every screen" }
    Item { width: 1; height: dc.d(12) }
    StudioSlider {
        visible: !!dc.topSize
        studio: dc.studio
        width: Math.min(dc.d(960), dc.width)
        fkey: "sl:top"
        value: dc.studio.model.topSizeValue
        min: dc.topSize ? dc.topSize.min : 0.6; max: dc.topSize ? dc.topSize.max : 2.0; step: dc.topSize ? dc.topSize.step : 0.05
        def: dc.topSize ? dc.topSize.def : 1.05
        defLabel: "Default"
        desc: "<b>Top bar size</b> Its strip and the window shelf it opens. Left and right to change it."
        onCommit: v => dc.studio.slide(dc.topSize, v)
    }
    Item { width: 1; height: dc.d(30) }
    StudioCap { studio: dc.studio; text: "Taskbar size"; note: dc.tsizeNote }
    Item { width: 1; height: dc.d(12) }
    Flow {
        width: dc.width
        spacing: dc.studio.cd(14)
        StudioSlider {
            visible: !!dc.tsize
            width: Math.min(dc.d(810), dc.width >= dc.d(1060) ? dc.width - dc.d(260) : dc.width)
            studio: dc.studio
            fkey: "sl:tsize"
            value: dc.studio.model.tsizeValue
            min: dc.tsize ? dc.tsize.min : 0.6; max: dc.tsize ? dc.tsize.max : 2.0; step: dc.tsize ? dc.tsize.step : 0.05
            def: dc.tsize ? dc.tsize.def : 1
            defLabel: dc.tsize ? dc.tsize.defLabel : "Standard"
            desc: "<b>Taskbar size</b> " + (dc.tsize ? dc.tsize.desc : "") + " Left and right to change it."
            onCommit: v => dc.studio.slide(dc.tsize, v)
        }
        StudioToggle {
            visible: !!dc.own
            studio: dc.studio
            fkey: "tg:uiown"
            text: "This screen"
            chosen: !!(dc.own && dc.own.on)
            desc: "<b>This screen</b> " + (chosen ? "On: only the " + (dc.own && dc.own.screenLabel ? dc.own.screenLabel : "current screen") + " uses this size."
                                                  : "Off: follows the global taskbar size.")
            onActivated: dc.studio.model.tool("ui:own")
        }
        StudioToggle {
            visible: !!(dc.auto && !(dc.own && dc.own.on))
            studio: dc.studio
            fkey: "tg:uiauto"
            text: "Automatic"
            chosen: !!(dc.auto && dc.auto.on)
            desc: "<b>Automatic</b> " + (chosen ? "On: each screen at its standard size × this." : "Off: this size on every screen.")
            onActivated: dc.studio.model.tool("ui:auto")
        }
    }
    Column {            // (a machine with one GPU has nothing to choose)
        visible: dc.studio.model.gpuCount > 1
        width: dc.width
        Item { width: 1; height: dc.d(30) }
        StudioCap { studio: dc.studio; text: "GPU rings"; note: "how the taskbar's system rings show this machine's " + dc.studio.model.gpuCount + " GPUs" }
        Item { width: 1; height: dc.d(12) }
        Flow {
            width: dc.width
            spacing: dc.studio.cd(14)
            Repeater {
                model: dc.studio.model.gpuRings
                StudioChip {
                    required property var modelData
                    studio: dc.studio
                    fkey: "gr:" + modelData.mode
                    icon: modelData.icon
                    text: modelData.name
                    chosen: dc.studio.model.gpuRingsValue === modelData.mode
                    act: "Use this"
                    desc: "<b>GPU rings: " + modelData.name + "</b> " + modelData.desc
                    onActivated: dc.studio.model.setGpuRings(modelData.mode)
                }
            }
        }
    }
    Item { width: 1; height: dc.d(30) }
    StudioCap { studio: dc.studio; text: "Clock backing"; note: "a soft frost behind the desk's clocks, so they read on any wallpaper" }
    Item { width: 1; height: dc.d(12) }
    Flow {
        width: dc.width
        spacing: dc.studio.cd(14)
        Repeater {
            model: dc.studio.model.backings
            StudioChip {
                required property var modelData
                studio: dc.studio
                fkey: "bk:" + modelData.mode
                icon: modelData.icon
                text: modelData.name
                chosen: dc.studio.model.backingValue === modelData.mode
                act: "Use this"
                desc: "<b>Clock backing: " + modelData.name + "</b> " + modelData.desc
                onActivated: dc.studio.model.setBacking(modelData.mode)
            }
        }
    }
    Item { width: 1; height: dc.d(30) }
    StudioCap { studio: dc.studio; text: "Clock date"; note: "the date under the desk's clocks" }
    Item { width: 1; height: dc.d(12) }
    Flow {
        width: dc.width
        spacing: dc.studio.cd(14)
        Repeater {
            model: dc.studio.model.dates
            StudioChip {
                required property var modelData
                studio: dc.studio
                fkey: "dt:" + modelData.mode
                icon: modelData.icon
                text: modelData.name
                chosen: dc.studio.model.dateValue === modelData.mode
                act: "Use this"
                desc: "<b>Clock date: " + modelData.name + "</b> " + modelData.desc
                onActivated: dc.studio.model.setDate(modelData.mode)
            }
        }
    }
    Item { width: 1; height: dc.d(30) }
    StudioCap { studio: dc.studio; text: "Depth effect"; note: "the wallpaper's foreground in front of the clock, as on a phone's lock screen" }
    Item { width: 1; height: dc.d(12) }
    Row {
        spacing: dc.d(20)
        StudioToggle {
            id: depthToggle
            studio: dc.studio
            fkey: "tg:depth"
            text: "Behind the scenery"
            chosen: dc.studio.model.depthOn
            desc: "<b>Depth effect</b> " + (chosen
                ? "On: the clock stands behind the nearest things in the wallpaper, with the date above the time."
                : "Off. Turning it on downloads " + dc.depthSize + " once: a depth model and its runtime.")
            onActivated: dc.studio.model.setDepth(!chosen)
        }
        Column {
            anchors.verticalCenter: depthToggle.verticalCenter
            spacing: dc.d(8)
            Text {
                text: dc.depthLine
                width: Math.min(implicitWidth, dc.width - depthToggle.width - dc.d(20))
                elide: Text.ElideRight
                color: dc.depthJob && dc.depthJob.state === "error" ? dc.studio.look.bad : dc.studio.look.fgDim
                font.family: Tokens.font.ui; font.pixelSize: dc.d(14.5)
            }
            Rectangle {         // the download's progress: a thin line that fills
                visible: dc.depthBusy
                width: dc.d(260); height: dc.d(4); radius: height / 2
                color: C.alpha(dc.studio.look.fg, 0.16)
                Rectangle {
                    width: parent.width * Math.max(0.04, Math.min(1, Number(dc.depthJob ? dc.depthJob.progress : 0) || 0))
                    height: parent.height; radius: parent.radius
                    color: dc.studio.look.primary
                    Behavior on width { NumberAnimation { duration: Tokens.ms(400); easing.type: Easing.OutCubic } }
                }
            }
        }
    }
}
