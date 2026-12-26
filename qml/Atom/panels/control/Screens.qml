import QtQuick
import QtQuick.Layouts
import org.kde.plasma.private.brightnesscontrolplugin as Bright
import "../parts"

// The control center's screens: a brightness level for each screen whose brightness can be set (Plasma's
// brightness control plugin: PowerDevil, which drives backlights, DDC/CI monitors and KWin's own dimming). The
// screen the panel is open on comes first, marked "this screen"; the others follow. Screens with nothing to set
// (no backlight, no DDC) aren't listed (`count` 0: none at all).
//
// A DDC monitor takes ~50 ms or more per write, so external screens get one write per 150 ms while dragged (the last
// value always sent at release) and a longer settle before the slider follows the monitor's answers again (Level).
// Never below 1 %: a black screen is hard to bring back. `dry` (tests, Shell.debug): nothing is set, each change is
// logged ("ATOM control brightness ...").
Card {
    id: scr
    property string screenName: ""
    property bool dry: false
    property Item focusItem: null
    title: rep.shown > 1 ? "Brightness" : "Screen"
    readonly property bool usable: bright.isBrightnessAvailable && rep.shown > 0
    readonly property int count: rep.shown
    // this screen's (the first there is when it has none): the panel's tall slider shows it
    readonly property Item mine: usable && rep.one >= 0 && rep.count > 0 ? rep.itemAt(rep.one) : null

    Bright.ScreenBrightnessControl { id: bright; isSilent: true }
    readonly property var here: { const s = Qt.application.screens; for (let i = 0; i < s.length; i++) if (s[i].name === scr.screenName) return s[i]; return null }
    // is this display the panel's own screen? (by kind for a laptop's panel, by model name for monitors and TVs)
    function isHere(label, internal) {
        if (internal) return /^(eDP|LVDS|DSI)/i.test(scr.screenName)
        const m = scr.here ? String(scr.here.model || "").trim() : ""
        return m.length >= 2 && String(label || "").toLowerCase().indexOf(m.toLowerCase()) >= 0
    }
    // "ASUSTek COMPUTER INC VG27AQA1A" -> "VG27AQA1A": the maker's name says nothing here
    function shortName(label) { return String(label || "").replace(/^.*\b(inc|ltd|corp|co|gmbh)\b\.?\s*/i, "") || String(label || "") }
    function kindIcon(label, internal) {
        if (internal) return "laptop"
        return /\btv\b|television/i.test(String(label || "")) ? "tv" : "monitor"
    }
    onHereChanged: if (dry && here) console.warn("ATOM control screen", screenName, JSON.stringify(here.manufacturer), JSON.stringify(here.model))
    function set(name, v) {
        if (dry) { console.warn("ATOM control brightness", name, v); return }
        bright.setBrightness(name, v)
    }

    GridLayout {        // (one column: Layout.row puts this screen first)
        Layout.fillWidth: true
        columns: 1
        rowSpacing: scr.u(2)
        Repeater {
            id: rep
            model: bright.displays
            property int shown: 0
            property int one: -1            // this screen's
            function recount() {
                let n = 0, first = -1, mine = -1
                for (let i = 0; i < count; i++) {
                    const it = itemAt(i)
                    if (!it || !it.usable) continue
                    n++
                    if (first < 0) first = i
                    if (mine < 0 && it.mine) mine = i
                }
                shown = n
                one = mine >= 0 ? mine : first
            }
            onCountChanged: Qt.callLater(recount)
            delegate: Level {
                id: dl
                required property var model
                required property int index
                readonly property bool usable: model.maxBrightness > 0
                readonly property bool mine: scr.isHere(model.label, model.isInternal)
                readonly property bool slow: !model.isInternal
                onUsableChanged: Qt.callLater(rep.recount)
                onMineChanged: Qt.callLater(rep.recount)
                visible: usable
                Layout.row: mine ? 0 : index + 1
                Layout.fillWidth: true
                pal: scr.pal; ui: scr.ui
                focused: scr.focusItem === dl
                icon: scr.kindIcon(model.label, model.isInternal)
                iconActs: false
                label: scr.shortName(model.label || model.displayName)
                sub: mine && rep.shown > 1 ? "this screen" : ""
                value: model.maxBrightness > 0 ? model.brightness / model.maxBrightness : 0
                floor: 0.01
                throttle: slow ? 150 : 0
                settle: slow ? 900 : 450
                onMoved: v => scr.set(model.displayName, Math.max(1, Math.round(v * model.maxBrightness)))
            }
        }
    }
}
