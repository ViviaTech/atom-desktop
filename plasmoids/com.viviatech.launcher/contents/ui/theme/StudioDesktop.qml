import QtQuick
import Atom
import Rice

// The Theme page's Desktop (every screen): the top bar's size and the taskbar's (Automatic: each screen at its
// standard size times this; off: this size on every screen), and the desk clock's backing (Off, When needed,
// Always: a soft frost behind its text). What the islands are made of lives in Materials.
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
}
