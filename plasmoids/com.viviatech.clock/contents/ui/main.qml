import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtCore
import org.kde.plasma.plasmoid
import Atom
import Rice

// The clock island: "Sun 8  04:10" in the bar's type (Inter Display, ui.clock_pt x the screen's UI size,
// like the stock clock it replaces): the time bright and bold, the date dimmer and lighter. A click opens the calendar on the shell's sheet (Atom
// panels/Calendar.qml), grown out of this island. On a bar at the screen's side the hours stand over the minutes, the date
// small under them. A small dot lights up when an event starts within half
// an hour. It keeps the agenda fresh: agenda.py every 15 minutes (it throttles: several clocks, one fetch).
PlasmoidItem {
    id: root

    RicePalette { id: pal; output: Screen.name }
    BarContext { id: ctx; widget: root }
    readonly property real ui: pal.uiScale * ctx.grow

    // the time, updated on the minute (no busy ticking)
    property date now: new Date()
    Timer {
        id: tick
        interval: 60000 - (Date.now() % 60000) + 50
        running: true
        onTriggered: { root.now = new Date(); interval = 60000 - (Date.now() % 60000) + 50; restart() }
    }

    // the agenda: fetched by agenda.py, watched here for the "soon" dot
    RiceShell { id: sh; onNewData: (source, data) => disconnectSource(source) }
    // every bar has a clock, but the islands show on one screen (kwin/rice_islands): delay the initial
    // check 2 s off login's critical path and deduplicate across screens via Shell.lastAgendaAt
    function refreshAgenda() {
        const nowMs = Date.now()
        if (nowMs - Shell.lastAgendaAt < 60000) return
        Shell.lastAgendaAt = nowMs
        sh.connectSource('python3 "$HOME/.config/plasma-rice/bin/agenda.py" >/dev/null #run')
    }
    Timer {
        interval: 2000
        running: Shell.barShown(root.Window.window ? Screen.name : "")
        onTriggered: root.refreshAgenda()
    }
    Timer {
        interval: 15 * 60 * 1000
        running: Shell.barShown(root.Window.window ? Screen.name : "")
        repeat: true
        onTriggered: root.refreshAgenda()
    }
    WatchedJson {
        id: agenda
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.cache/rice/calendar.json"
    }
    readonly property var soon: {
        const t = now.getTime()
        for (const e of ((agenda.value || {}).events || [])) {
            if (e.allDay) continue
            const s = new Date(e.start).getTime()
            if (s > t && s - t <= 30 * 60000) return e
        }
        return null
    }

    toolTipMainText: Qt.formatDate(now, "dddd, d MMMM yyyy")
    toolTipSubText: soon ? "Soon: " + soon.title + " at " + Qt.formatTime(new Date(soon.start), "HH:mm") : "Calendar" + Hotkeys.after("calendar")
    preferredRepresentation: compactRepresentation

    compactRepresentation: Island {
        id: compact
        kind: "calendar"
        // whole pixels: the panel sizes a widget to the floor of a fractional width but keeps the room,
        // and the island's glass then parts at the joint (a hairline of wallpaper)
        Layout.minimumWidth: ctx.upright ? 0 : Math.ceil(row.implicitWidth) + 2 * Math.round(Tokens.space.md * root.ui)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: ctx.upright ? Math.ceil(column.implicitHeight) + 2 * Math.round(Tokens.space.md * root.ui) : 0
        Layout.preferredHeight: Layout.minimumHeight
        Layout.fillHeight: !ctx.upright
        Layout.fillWidth: ctx.upright
        Column {
            id: column
            visible: ctx.upright
            anchors.centerIn: parent
            Repeater {
                model: ["HH", "mm"]
                Text {
                    required property string modelData
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatTime(root.now, modelData)
                    color: compact.open ? pal.primary : pal.fg
                    font.family: "Inter Display"
                    font.weight: Font.Bold
                    font.pixelSize: Math.round(20 * root.ui)
                    font.features: { "tnum": 1 }
                    lineHeight: 0.96
                    Behavior on color { ColorAnimation { duration: Tokens.fast } }
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: Math.round(4 * root.ui)
                text: Qt.formatDate(root.now, "d MMM").replace(/\.$/, "")
                color: compact.open ? C.alpha(pal.primary, 0.8) : pal.fgDim
                font.family: Tokens.font.ui
                font.weight: Font.Medium
                font.pixelSize: Math.max(9, Math.round(10 * root.ui))
                // (a language with long month names)
                width: Math.min(implicitWidth, compact.width - Math.round(4 * root.ui))
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 7
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            Item {
                visible: root.soon !== null
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.round(6 * root.ui); height: Math.round(12 * root.ui)
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: width; radius: width / 2; color: pal.primary }
            }
        }
        Row {
            id: row
            visible: !ctx.upright
            anchors.centerIn: parent
            spacing: Math.round(7 * root.ui)
            // the time leads (bright, bold, digits of one width: the island never shifts by the minute);
            // the date steps back (dimmer, lighter)
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.formatDate(root.now, "ddd d")
                color: compact.open ? C.alpha(pal.primary, 0.8) : pal.fgDim
                font.family: "Inter Display"
                font.weight: Font.Medium
                font.pointSize: Math.max(6, Math.round(11 * root.ui))
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Qt.formatTime(root.now, "HH:mm")
                color: compact.open ? pal.primary : pal.fg
                font.family: "Inter Display"
                font.weight: Font.Bold
                font.pointSize: Math.max(6, Math.round(11 * root.ui))
                font.features: { "tnum": 1 }
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            Rectangle {     // an event within half an hour
                anchors.verticalCenter: parent.verticalCenter
                visible: root.soon !== null
                width: Math.round(6 * root.ui); height: width; radius: width / 2
                color: pal.primary
            }
        }
    }
    // never shown (the panel is the shell's), but a panel applet draws nothing without one
    fullRepresentation: Item {}
}
