import QtQuick
import Atom
import Rice

// The Theme page's Desktop (every screen): the icons (StudioIcons), the top bar's size, whether what's playing shows on the desk, the desk clock's backing (Off, When needed, Always: a
// soft frost behind its text), its date (Automatic, Short, Full, Hidden) and its depth effect (the wallpaper's
// foreground in front of the time; off by default: turning it on downloads a model and its runtime once, shown here as
// it goes). The taskbar has a section of its own (StudioTaskbar).
Column {
    id: dc
    required property Item studio
    readonly property var lk: studio.look
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    readonly property var topSize: ((studio.row("top") || { items: [] }).items || [])[0] || null

    StudioIcons { studio: dc.studio; width: dc.width }
    Item { width: 1; height: dc.d(30) }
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
    StudioCap { studio: dc.studio; text: "Music on the desk"; note: "what's playing: a card beside one screen's clock, a line under the others'" }
    Item { width: 1; height: dc.d(12) }
    StudioToggle {
        studio: dc.studio
        fkey: "tg:music"
        text: chosen ? "On" : "Off"
        chosen: dc.studio.model.deskMusic
        desc: "<b>Music on the desk</b> " + (chosen ? "On: it comes up while something plays." : "Off: the desk's clocks stay clocks.")
        onActivated: dc.studio.model.setDeskMusic(!chosen)
    }
    Item { width: 1; height: dc.d(30) }
    StudioCap { studio: dc.studio; text: "Depth effect"; note: "the wallpaper's foreground in front of the clock, as on a phone's lock screen" }
    Item { width: 1; height: dc.d(12) }
    StudioDepth {
        studio: dc.studio
        fkey: "tg:depth"
        on: dc.studio.model.depthOn
        saysOn: "On · where the wallpaper has room for it; elsewhere the clock stays as it was"
        desc: "<b>Depth effect</b> " + (on
            ? "On: the clock stands behind the nearest things in the wallpaper, with the date above the time."
            : "Off. Turning it on " + cost + ": a depth model and its runtime.")
        onToggled: dc.studio.model.setDepth(!on)
    }
}
