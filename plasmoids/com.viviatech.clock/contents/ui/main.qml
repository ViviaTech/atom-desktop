import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import QtCore
import org.kde.plasma.plasmoid
import Atom
import Rice

// The clock island: "Sun 8  04:10" in the type of titles and clocks (fonts.wide, ui.clock_pt x the screen's UI size,
// like the stock clock it replaces): the time bright and bold, the date dimmer and lighter. A click opens the calendar on the shell's sheet (Atom
// panels/calendar), grown out of this island. On a bar at the screen's side the hours stand over the minutes, the date
// small under them. The date can be long or left out, the seconds counted too (taskbar.clock.*, each screen's own). A small dot lights up when an event starts within half
// an hour. It keeps the agenda fresh: agenda.py every 15 minutes (it throttles: several clocks, one fetch).
PlasmoidItem {
    id: root

    RicePalette { id: pal; output: Screen.name }
    BarContext { id: ctx; widget: root }
    readonly property real ui: pal.uiScale * ctx.grow

    // "short", "long" (short too where the bar is short of room) or "off"
    readonly property string wanted: Prefs.get("taskbar.clock.date", pal)
    readonly property string dated: root.wanted === "long" && fit.step >= 1 && !ctx.upright ? "short" : root.wanted
    readonly property bool secs: Prefs.get("taskbar.clock.secs", pal)
    BarFit { id: fit; widget: root }
    // (what it takes with the long date, then with the short one)
    readonly property var riceFit: root.wanted === "long" && !ctx.upright ? ["dddd, d MMMM", "ddd d"].map(p => root.along(dateIs.advanceWidth(Region.date(root.today, p)))) : undefined
    readonly property font dateFont: Qt.font({ family: Tokens.font.display, weight: Font.Medium, pointSize: Math.max(6, Math.round(11 * root.ui)) })
    readonly property font timeFont: Qt.font({ family: Tokens.font.display, weight: Font.Bold, pointSize: Math.max(6, Math.round(11 * root.ui)), features: { "tnum": 1 } })
    FontMetrics { id: dateIs; font: root.dateFont }
    FontMetrics { id: timeIs; font: root.timeFont }
    function along(date) {
        const gap = Math.round(7 * root.ui)
        return Math.ceil(date + gap + timeIs.advanceWidth(Region.time(new Date(2000, 0, 1, 20), root.secs)) + (root.soon ? gap + Math.round(6 * root.ui) : 0)) + 2 * Math.round(Tokens.space.md * root.ui)
    }

    // the time, updated on the minute, or on the second where they're counted and seen (no busy ticking)
    property date now: new Date()
    property date today: new Date()
    readonly property int beat: root.secs && Shell.barShown(root.Window.window ? Screen.name : "") ? 1000 : 60000
    onBeatChanged: tick.next()
    Timer {
        id: tick
        running: true
        interval: 60050 - Date.now() % 60000
        function next() { root.now = new Date(); if (root.now.getDate() !== root.today.getDate()) root.today = root.now; interval = root.beat - Date.now() % root.beat + (root.beat > 1000 ? 50 : 15); restart() }
        onTriggered: next()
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

    toolTipMainText: Region.date(now, "dddd, d MMMM yyyy")
    toolTipSubText: soon ? "Soon: " + soon.title + " at " + Region.time(new Date(soon.start)) : "Calendar" + Hotkeys.after("calendar")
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
                model: [Region.hours(root.now), Region.minutes(root.now)].concat(root.secs ? [Region.seconds(root.now)] : [])
                Text {
                    required property string modelData
                    required property int index
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: modelData
                    color: compact.open ? pal.primary : index > 1 ? pal.fgDim : pal.fg
                    font.family: Tokens.font.display
                    font.weight: Font.Bold
                    font.pixelSize: Math.round((index > 1 ? 15 : 20) * root.ui)
                    font.features: { "tnum": 1 }
                    lineHeight: 0.96
                    Behavior on color { ColorAnimation { duration: Tokens.fast } }
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.dated !== "off"
                topPadding: Math.round(4 * root.ui)
                text: (root.dated === "long" ? Region.date(root.now, "ddd") + "\n" : "") + Region.date(root.now, "d MMM")
                horizontalAlignment: Text.AlignHCenter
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
                visible: root.dated !== "off"
                text: Region.date(root.now, root.dated === "long" ? "dddd, d MMMM" : "ddd d")
                color: compact.open ? C.alpha(pal.primary, 0.8) : pal.fgDim
                font: root.dateFont
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Region.time(root.now, root.secs)
                color: compact.open ? pal.primary : pal.fg
                font: root.timeFont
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
