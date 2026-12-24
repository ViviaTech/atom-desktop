import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.private.volume as Vol
import Atom
import Rice

// The small Control Center: the system's glyphs without your apps' icons, and a small panel (Atom panels/Control.qml, kind
// "quick": this screen's brightness, the sound, four switches, a way on to the whole control center). The lighter
// alternative to the status island (com.viviatech.status): the same role (X-Plasma-Provides), so Plasma's "Show
// Alternatives" swaps one for the other. The wheel over it is the volume.
PlasmoidItem {
    id: root

    RicePalette { id: pal; output: Screen.name }
    BarContext { id: ctx; widget: root }
    readonly property real ui: pal.uiScale * ctx.grow
    readonly property var sink: { const s = Vol.PreferredDevice.sink; return s && s.name !== "auto_null" ? s : null }
    Vol.GlobalConfig { id: conf }

    toolTipMainText: "Control Center" + Hotkeys.after("quick")
    toolTipSubText: "Sound, brightness, Wi-Fi, Bluetooth\nWheel: the volume"
    preferredRepresentation: compactRepresentation

    // the status island's shortcut comes along when Plasma swaps the two (Meta+V: the clipboard's history)
    Connections {
        target: Plasmoid
        function onActivated() {
            if (Shell.kind === "clipboard") { Shell.close("clipboard"); return }
            const scr = Shell.home(Screen.name)
            Shell.open("clipboard", scr, Shell.statusIsland(scr))
        }
    }
    onExpandedChanged: if (expanded) Qt.callLater(() => { root.expanded = false })

    // a notch is plasma-pa's step, up to its maximum (a volume already above it can only go down)
    function nudge(notches) {
        const s = root.sink
        if (!s || s.volumeWritable === false) return
        const step = 65536 * Math.max(1, conf.volumeStep || 5) / 100, top = 65536 * (conf.raiseMaximumVolume ? 1.5 : 1)
        const v = Math.round(Math.max(0, Math.min(Math.max(top, s.volume), s.volume + notches * step)))
        if (Shell.debug) { console.warn("ATOM quick volume", v); return }
        s.volume = v
        if (v <= 0) s.muted = true
        else if (s.muted) s.muted = false
    }

    compactRepresentation: Item {
        // (whole pixels: the panel keeps the room of a fractional width, a hairline of wallpaper)
        Layout.minimumWidth: ctx.upright ? 0 : Math.ceil(sys.implicitWidth + 2 * Tokens.space.xs * root.ui)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: ctx.upright ? Math.ceil(sys.implicitHeight + 2 * Tokens.space.xs * root.ui) : 0
        Layout.preferredHeight: Layout.minimumHeight
        Layout.fillHeight: !ctx.upright
        Layout.fillWidth: ctx.upright
        SystemIsland {
            id: sys
            anchors.centerIn: parent
            width: ctx.upright ? parent.width : implicitWidth
            height: ctx.upright ? implicitHeight : parent.height
            upright: ctx.upright
            ricePalette: pal
            ui: root.ui
            kind: "quick"
            property real wheelRest: 0
            onWheel: wheel => {
                sys.wheelRest += wheel.angleDelta.y                 // a notch is 120; touchpads send many small ones
                const notches = Math.trunc(sys.wheelRest / 120)
                if (notches === 0) return
                sys.wheelRest -= notches * 120
                root.nudge(notches)
            }
        }
    }
    // never shown (the panel is the shell's), but a panel applet draws nothing without one
    fullRepresentation: Item {}
}
