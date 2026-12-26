import QtQuick
import QtQuick.Layouts
import org.kde.notificationmanager as NM
import Atom
import Rice
import "quiet.js" as Quiet

// Do Not Disturb: a press is until it's turned off; its page, until when.
ControlSwitch {
    id: s
    property int tick: 0                        // (its end is a time: asked again when that comes)
    readonly property var until: notes.notificationsInhibitedUntil
    readonly property bool ends: on && !Quiet.forever(until, new Date())
    on: { void tick; return Quiet.on(until, new Date()) }
    icon: on ? "do_not_disturb_on" : "notifications"
    label: { void tick; return Quiet.label(until, new Date(), Region.time, d => Region.date(d, "ddd")) }
    settings: "kcm_notifications"
    function enter() { tick++ }
    function press() { act("dnd " + (on ? "off" : "on"), () => set(on ? null : Quiet.options(new Date()).pop().until)) }
    function set(until) {
        notes.notificationsInhibitedUntil = until || undefined
        if (!until) notes.revokeApplicationInhibitions()
        notes.save()
    }
    NM.Settings { id: notes }
    Timer { running: s.ends; interval: s.ends ? Math.max(1000, Math.min(86400000, s.until - new Date() + 500)) : 1000; onTriggered: s.tick++ }

    page: Component {
        ColumnLayout {
            spacing: Math.round(8 * s.ui)
            Repeater {
                model: Quiet.options(new Date()).concat(s.on ? [{ id: "off", title: "Turn it off", until: null }] : [])
                delegate: PanelRow {
                    required property var modelData
                    pal: s.pal; ui: s.ui
                    glyph: ({ hour: "timelapse", evening: "wb_twilight", morning: "bedtime", forever: "do_not_disturb_on", off: "notifications" })[modelData.id]
                    title: modelData.title
                    sub: ["hour", "evening", "morning"].indexOf(modelData.id) >= 0 ? "Until " + Region.time(modelData.until) : ""
                    quiet: modelData.id === "off"
                    onClicked: { s.act("dnd " + modelData.id, () => s.set(modelData.until)); s.back() }
                }
            }
        }
    }
}
