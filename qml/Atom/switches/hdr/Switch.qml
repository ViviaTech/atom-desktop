import QtQuick
import QtQuick.Layouts
import Atom
import Rice
import "hdr.js" as Hdr

// HDR on the lit screens that can (`atom hdr`, atom/displays.py). hdr.json is kept by displayd as screens change and looked at again
// each time the Control Center comes up, so it's there at once. With several, its page switches each on its own.
ControlSwitch {
    id: s
    WatchedJson { id: file; path: s.home + "/.local/state/rice/hdr.json" }
    property var want: ({})                     // connector -> what was asked, until kscreen-doctor answers
    property int asks: 0
    readonly property var screens: Hdr.screens(file.value && Array.isArray(file.value.screens) ? file.value.screens : [], want, screenName)
    readonly property string connectors: JSON.stringify(screens.map(x => x.connector))
    icon: on ? "hdr_on" : "hdr_off"
    on: screens.some(x => x.hdr)
    busy: Object.keys(want).length > 0
    here: screens.length > 0
    why: "shows with an HDR screen"
    settings: "kcm_kscreen"
    function enter() {
        if (Shell.debug) return                 // (it writes the real file)
        const at = asks
        atom(["hdr", "probe"], out => { if (at === asks && !busy && out) file.take(out) })
    }
    function press() { const plan = Hdr.togglePlan(screens); if (plan) set(plan.connectors, plan.on) }
    function set(which, on) {
        const those = which.filter(c => /^[A-Za-z0-9._-]+$/.test(c))
        if (busy || !those.length) return
        act("hdr " + (on ? "on " : "off ") + those.join(" "), () => {
            asks++
            want = Object.assign({}, ...those.map(c => ({ [c]: on })))
            slow.restart()
            atom(["hdr", on ? "on" : "off"].concat(those), out => { slow.stop(); if (out) file.take(out); s.want = ({}) })
        })
    }
    Timer { id: slow; interval: 6000; onTriggered: { s.want = ({}); file.read() } }

    page: screens.length > 1 ? list : null
    Component {
        id: list
        ColumnLayout {
            spacing: Math.round(8 * s.ui)
            Repeater {
                model: JSON.parse(s.connectors)
                delegate: PanelRow {
                    required property string modelData
                    readonly property var scr: s.screens.find(x => x.connector === modelData) || ({ connector: modelData, name: modelData, label: "", internal: false, tv: false, hdr: false, here: false })
                    pal: s.pal; ui: s.ui
                    glyph: scr.internal ? "laptop" : scr.tv ? "tv" : "monitor"
                    title: scr.name || scr.label || scr.connector
                    sub: Hdr.rowSub(scr)
                    on: scr.hdr
                    onClicked: s.set([scr.connector], !scr.hdr)
                }
            }
        }
    }
}
