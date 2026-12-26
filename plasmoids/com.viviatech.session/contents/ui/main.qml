import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import Atom
import Rice

// The session island: the power glyph on the bar. A click opens the power overlay (Atom PowerWindow): a
// ripple of blur spreads from this island over every screen and the session's actions come up big here. Or it locks at once
// (taskbar.power.opens "lock"): then holding it opens the overlay.
PlasmoidItem {
    id: root

    RicePalette { id: pal; output: Screen.name }
    BarContext { id: ctx; widget: root }
    readonly property real uiScale: pal.uiScale * ctx.grow

    readonly property bool locks: Prefs.get("taskbar.power.opens", pal) === "lock"
    RiceShell { id: sh }

    toolTipMainText: root.locks ? "Lock" : "Session"
    toolTipSubText: root.locks ? "Hold it to sleep, log out, restart or shut down" : "Lock, sleep, log out, restart, shut down"
    preferredRepresentation: compactRepresentation

    compactRepresentation: Island {
        id: compact
        kind: "power"
        does: root.locks ? () => Shell.act("power button", "lock", () => sh.exec("lock", ["loginctl", "lock-session"])) : null
        onPressAndHold: compact.show()
        // the same side padding as every rice bar widget
        // whole pixels: the panel sizes a widget to the floor of a fractional width but keeps the room,
        // and the island's glass then parts at the joint (a hairline of wallpaper)
        Layout.minimumWidth: ctx.upright ? 0 : Math.ceil(power.implicitWidth + 2 * Tokens.space.md * root.uiScale)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: ctx.upright ? Math.ceil(power.implicitHeight + (ctx.padStart + ctx.padEnd) * root.uiScale) : 0
        Layout.preferredHeight: Layout.minimumHeight
        Layout.fillHeight: !ctx.upright
        Layout.fillWidth: ctx.upright
        // it shares the status island: a hairline from what's before it, in the 6 px the islands style leaves
        // between widgets (as the status island's own divider)
        Rectangle {
            visible: !ctx.upright
            x: -3
            anchors.verticalCenter: parent.verticalCenter
            width: 1
            height: Math.round(16 * root.uiScale)
            color: C.alpha(pal.fg, 0.18)
        }
        Text {      // the island around it lights up on hover (the bar's style); the icon turns and warms
            id: power
            anchors.centerIn: parent
            anchors.verticalCenterOffset: ctx.upright ? (ctx.padStart - ctx.padEnd) * root.uiScale / 2 : 0
            text: "power_settings_new"
            color: compact.containsMouse || compact.open ? pal.bad : pal.fg
            font.family: Tokens.font.icons
            font.pixelSize: Math.round(24 * root.uiScale)
            rotation: compact.containsMouse || compact.open ? 90 : 0
            // one turn per hover, barely past the mark: not a loop, and no bouncy overshoot
            Behavior on rotation { NumberAnimation { duration: Tokens.slow; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
            Behavior on color { ColorAnimation { duration: Tokens.fast } }
        }
    }
    // never shown (the panel is the shell's), but a panel applet draws nothing without one
    fullRepresentation: Item {}
}
