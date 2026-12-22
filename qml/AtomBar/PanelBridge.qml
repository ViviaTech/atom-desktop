import QtQuick
import org.kde.plasma.workspace.dbus as DBus
import "bridge.js" as B

// Plasma's window settings of one bar (docs/taskbar/README.md 4.6, decision 3: Plasma owns them). Reads them live
// from the bar's PanelView (its properties notify), writes them through Plasma's scripting API: one queue per bar,
// changes made in the same moment go out as one script, and changes made while one is on its way wait for it.
// The values are bridge.js's. The focus shortcut is the bar's own applet's (Plasmoid.globalShortcut).
//
//   bar.bridge.set({ location: "top", thickness: 44 })
//   bar.bridge.removeWidgets([12])
//   bar.bridge.state          every value now, plus `screen` (its name) and `configuring` (KDE's panel settings open)
//
// Made by Bar.qml, one per bar (`bar.bridge`).
QtObject {
    id: bridge
    required property Item bar
    readonly property var win: bridge.bar ? bridge.bar.win : null
    readonly property int panelId: bridge.bar ? bridge.bar.applet.id : -1

    readonly property string location: B.locationName(bridge.bar ? bridge.bar.edge : 4)
    readonly property string alignment: B.alignmentName(bridge.win ? bridge.win.alignment : 0)
    readonly property string lengthMode: B.lengthModeName(bridge.win ? bridge.win.lengthMode : 0)
    readonly property int offset: bridge.win ? bridge.win.offset : 0
    readonly property int length: bridge.win ? bridge.win.length : 0
    readonly property int minimumLength: bridge.win ? bridge.win.minimumLength : 0
    readonly property int maximumLength: bridge.win ? bridge.win.maximumLength : 0
    readonly property int thickness: bridge.win ? bridge.win.thickness : 0
    readonly property string hiding: B.hidingName(bridge.win ? bridge.win.visibilityMode : 0)
    readonly property string opacity: B.opacityName(bridge.win ? bridge.win.opacityMode : 0)
    readonly property bool floating: !!bridge.win && !!bridge.win.floating
    readonly property bool floatingApplets: !!bridge.win && !!bridge.win.floatingApplets
    readonly property bool configuring: !!bridge.win && !!bridge.win.userConfiguring
    readonly property string screen: bridge.bar ? bridge.bar.screenName : ""
    readonly property string focusShortcut: bridge.bar && bridge.bar.applet.globalShortcut
                                            ? String(bridge.bar.applet.globalShortcut) : ""
    readonly property var state: ({
        location: bridge.location, alignment: bridge.alignment, lengthMode: bridge.lengthMode, offset: bridge.offset,
        length: bridge.length, minimumLength: bridge.minimumLength, maximumLength: bridge.maximumLength,
        thickness: bridge.thickness, hiding: bridge.hiding, opacity: bridge.opacity, floating: bridge.floating,
        floatingApplets: bridge.floatingApplets, screen: bridge.screen, configuring: bridge.configuring,
        focusShortcut: bridge.focusShortcut
    })

    // what a write said: "ok", "gone" (no such panel), "no screen", "failed" (D-Bus); keys Plasma can't take
    signal wrote(string result, var values)
    signal refused(var keys)

    property var pending: ({})
    property var sending: ({})              // (on their way to Plasma)
    property bool busy: false
    // values: any of bridge.js's; `screen` may be a screen's name; `focusShortcut` a key sequence ("" = none)
    function set(values) {
        const v = Object.assign({}, values || {})
        if ("focusShortcut" in v) {
            bridge.bar.applet.globalShortcut = String(v.focusShortcut || "")
            delete v.focusShortcut
        }
        if (typeof v.screen === "string") {
            const s = Array.prototype.find.call(Qt.application.screens, x => x.name === v.screen)
            v.screen = s ? { x: s.virtualX, y: s.virtualY, width: s.width, height: s.height } : null
        }
        const c = B.clean(v)
        if (c.bad.length) {
            console.warn("Atom bar", bridge.panelId, "can't set", c.bad.join(", "))
            bridge.refused(c.bad)
        }
        if (!Object.keys(c.ok).length)
            return
        bridge.pending = Object.assign({}, bridge.pending, c.ok)
        Qt.callLater(bridge.flush)
    }
    // widgets off this bar for good, nothing to undo (bridge.js removeScript())
    function removeWidgets(ids) {
        if (ids && ids.length)
            DBus.SessionBus.asyncCall({ service: "org.kde.plasmashell", path: "/PlasmaShell", iface: "org.kde.PlasmaShell",
                                        member: "evaluateScript", arguments: [B.removeScript(bridge.panelId, ids)] })
    }
    function flush() {
        if (bridge.busy || !Object.keys(bridge.pending).length)
            return
        const values = bridge.pending
        bridge.pending = {}
        bridge.sending = values
        bridge.busy = true
        const r = DBus.SessionBus.asyncCall({ service: "org.kde.plasmashell", path: "/PlasmaShell",
                                              iface: "org.kde.PlasmaShell", member: "evaluateScript",
                                              arguments: [B.script(bridge.panelId, values)] })
        r.finished.connect(() => {
            const out = r.isError ? "failed" : String(r.value && r.value.value !== undefined ? r.value.value : r.value || "").trim()
            r.destroy()
            bridge.busy = false
            bridge.sending = {}
            bridge.wrote(out, values)
            Qt.callLater(bridge.flush)              // (what came while this one was on its way)
        })
    }
}
