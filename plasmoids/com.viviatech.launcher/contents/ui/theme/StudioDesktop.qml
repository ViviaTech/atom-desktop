import QtQuick
import Atom
import Rice

// The Theme page's Desktop (every screen): how the clock looks (the quiet one, or a face of the lock screen's, each drawn on
// the screen's own wallpaper), what's behind the quiet one (Off, When needed, Always: a soft frost behind its text; Glass), its date
// (Automatic, Short, Full, Hidden) and its depth effect (the wallpaper's foreground in front of the time; off by default:
// turning it on downloads a model and its runtime once, shown here as it goes); whether what's playing shows on the desk;
// the icons (StudioIcons). The taskbar and the top strip are the look deck's.
Column {
    id: dc
    required property Item studio
    readonly property var lk: studio.look
    readonly property var model: studio.model
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    // the screen the cards show: the one being edited, else this one
    readonly property string screen: model.target === "all" ? studio.screenName : model.target
    readonly property var given: { const s = (model.clockData && model.clockData.screens) || {}; return s[screen] || s[(model.clockData || {}).main] || null }
    readonly property string thumb: { const s = (model.screens || []).find(x => x.name === screen); return s ? model.pic(s.thumb) : "" }

    component Gap: Item { width: 1; height: dc.d(30) }
    component Below: Item { width: 1; height: dc.d(12) }

    StudioCap { studio: dc.studio; text: "Clock"; note: "the desktop's; the lock screen has its own" }
    Below { }
    StudioFaces {
        id: cards
        studio: dc.studio
        prefix: "ck:"
        desk: true
        faces: dc.model.clockStyles
        given: dc.given
        thumb: dc.thumb
        current: dc.model.clockStyle
        plainId: "quiet"
        onChosen: id => dc.model.setClock(id)
        plain: Item {           // the quiet clock where it stands, in its own proportions (com.viviatech.desk's widgets/clock/Quiet.qml)
            id: quiet
            readonly property var q: dc.given && dc.given.quiet && dc.given.quiet.clock ? dc.given.quiet : null
            readonly property real k: q ? cards.picW / dc.given.w : 1
            readonly property real bh: q ? q.clock.h : 1
            readonly property bool toRight: !!q && q.align === "right"
            readonly property bool stacked: !!q && !!q.stacked
            readonly property color ink: q && q.ink === "dark" ? Tokens.neutral.dark : Tokens.neutral.light
            readonly property real pad: Math.max(Math.min(q ? q.clock.w : 0, bh) * 0.07, 30)
            Column {
                visible: quiet.q !== null
                transformOrigin: Item.TopLeft
                scale: quiet.k
                x: quiet.q ? (quiet.q.clock.x + quiet.pad) * quiet.k : 0
                y: quiet.q ? (quiet.q.clock.y + quiet.bh * (quiet.stacked ? 0.14 : 0.2)) * quiet.k : 0
                width: quiet.q ? quiet.q.clock.w - 2 * quiet.pad : 0
                component Row_: Text {
                    property real px: 1
                    property real spaced: 0
                    font.pixelSize: Math.max(1, px)
                    font.letterSpacing: px * spaced
                    width: parent.width
                    horizontalAlignment: quiet.toRight ? Text.AlignRight : Text.AlignLeft
                    color: quiet.ink
                    renderType: Text.CurveRendering
                }
                Row_ {
                    textFormat: Text.StyledText
                    text: "<b>" + Region.hours(cards.now) + "</b>" + (quiet.stacked ? "<br>" : ":") + Region.minutes(cards.now)
                    font.family: Tokens.font.display; font.weight: Font.ExtraLight
                    px: quiet.bh * (quiet.stacked ? 0.27 : 0.36)
                    lineHeight: 0.9
                }
                Row_ {
                    visible: Prefs.get("desk.clock.date") !== "off"
                    text: Region.date(cards.now, quiet.stacked || Prefs.get("desk.clock.date") === "short" ? "ddd  ·  d MMM" : "dddd  ·  d MMMM").toUpperCase()
                    opacity: 0.76
                    font.family: Tokens.font.ui; font.weight: Font.DemiBold
                    px: quiet.bh * (quiet.stacked ? 0.045 : 0.062); spaced: 0.32
                }
            }
        }
    }
    Column {
        visible: dc.model.clockQuiet
        width: dc.width
        Gap { }
        StudioCap { studio: dc.studio; text: "Clock backing"; note: "a soft frost behind the clock, so it reads on any wallpaper" }
        Below { }
        Flow {
            width: dc.width
            spacing: dc.studio.cd(14)
            Repeater {
                model: dc.model.backings
                StudioChip {
                    required property var modelData
                    studio: dc.studio
                    fkey: "bk:" + modelData.mode
                    icon: modelData.icon
                    text: modelData.name
                    chosen: dc.model.backingValue === modelData.mode
                    desc: "<b>Clock backing: " + modelData.name + "</b> " + modelData.desc
                    onActivated: dc.model.setBacking(modelData.mode)
                }
            }
        }
    }
    Gap { }
    StudioCap { studio: dc.studio; text: "Clock date"; note: "the date by the time" }
    Below { }
    Flow {
        width: dc.width
        spacing: dc.studio.cd(14)
        Repeater {
            model: dc.model.dates
            StudioChip {
                required property var modelData
                studio: dc.studio
                fkey: "dt:" + modelData.mode
                icon: modelData.icon
                text: modelData.name
                chosen: dc.model.dateValue === modelData.mode
                desc: "<b>Clock date: " + modelData.name + "</b> " + modelData.desc
                onActivated: dc.model.setDate(modelData.mode)
            }
        }
    }
    Gap { }
    StudioCap { studio: dc.studio; text: "Depth effect"; note: "the wallpaper's foreground in front of the clock, as on a phone's lock screen" }
    Below { }
    StudioDepth {
        studio: dc.studio
        fkey: "tg:depth"
        on: dc.model.depthOn
        saysOn: "On · where the wallpaper has room for it; elsewhere the clock stays as it was"
        desc: "<b>Depth effect</b> " + (on
            ? "On: the clock stands behind the nearest things in the wallpaper."
            : "Off. Turning it on " + cost + ": a depth model and its runtime.")
        onToggled: dc.model.setDepth(!on)
    }
    Gap { }
    StudioCap { studio: dc.studio; text: "Music on the desk"; note: "what's playing: a card beside one screen's clock, a line under the others'" }
    Below { }
    StudioToggle {
        studio: dc.studio
        fkey: "tg:music"
        text: chosen ? "On" : "Off"
        chosen: dc.model.deskMusic
        desc: "<b>Music on the desk</b> " + (chosen ? "On: it comes up while something plays." : "Off: the desk's clocks stay clocks.")
        onActivated: dc.model.setDeskMusic(!chosen)
    }
    Gap { }
    StudioIcons { studio: dc.studio; width: dc.width }
}
