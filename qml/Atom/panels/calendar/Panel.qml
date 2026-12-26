import QtQuick
import QtQuick.Layouts
import QtCore
import Atom
import Rice
import "../parts"

// The calendar panel (the clock island): the month on the left (today a filled circle, holidays in the
// tertiary colour, events as dots under their day; months slide when you change them) and the chosen
// day's agenda on the right (its weather, its holiday, its events, and, on today, what's next): always a day of the month
// beside it; the other way round where the agenda comes first (its options: addon.json). Data: agenda.py (~/.cache/rice/calendar.json: the holidays where you are + your calendars, which Atom
// Settings connects). Keys: arrows move the day, Page Up/Down the month, Home goes back to today, Enter connects a
// calendar while there's none, Esc closes.
SheetContent {
    id: cal

    readonly property real cell: u(44)
    readonly property real gridW: 7 * cell
    readonly property real agendaW: u(300)
    implicitWidth: gridW + u(28) + agendaW
    readonly property bool agendaFirst: options.first === "agenda"
    readonly property int firstDay: options.week === "mon" ? 1 : options.week === "sun" ? 0 : Region.firstDay()
    implicitHeight: Math.max(left.implicitHeight, u(360))

    // ------------------------------------------------------------------ data
    WatchedJson {
        id: agenda
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.cache/rice/calendar.json"
    }
    WatchedJson { id: sky; path: cal.options.weather === false ? "" : String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.cache/rice/weather.json" }
    // the chosen day's: { icon, words }; null for a day nobody knows yet
    readonly property var weather: {
        const w = options.weather === false ? null : sky.value, d = w && (w.days || []).find(x => x.date === key(selected))
        if (!d) return null
        const now = todayPicked && w.now
        return now ? { icon: Sky.icon(w.now.code, w.now.day), words: Region.temp(w.now.temp) + "°, " + Sky.word(w.now.code).toLowerCase() + " · up to " + Region.temp(d.hi) + "°" }
                   : { icon: Sky.icon(d.code, true), words: Sky.word(d.code) + ", " + Region.temp(d.lo) + "° to " + Region.temp(d.hi) + "°" }
    }
    RiceShell { id: sh; onNewData: (source, data) => disconnectSource(source) }
    readonly property var feed: agenda.value || ({})      // (not `data`: every Item has one)
    readonly property var feeds: feed.feeds || []
    readonly property bool known: !!feed.updated            // (before the first answer: nothing to say about calendars)
    function key(d) { return Qt.formatDate(d, "yyyy-MM-dd") }
    function dayOf(iso) {       // "2026-11-20" (all day) or "2026-11-10T15:00+00:00"
        if (iso.length <= 10) { const p = iso.split("-"); return new Date(+p[0], +p[1] - 1, +p[2]) }
        return new Date(iso)
    }
    // day key -> its events (all-day ones on every day they cover)
    readonly property var byDay: {
        const out = {}
        for (const e of (feed.events || [])) {
            if (e.allDay) {
                const end = dayOf(e.end), d = dayOf(e.start)
                do { (out[key(d)] = out[key(d)] || []).push(e); d.setDate(d.getDate() + 1) } while (d < end)
            } else {
                const k = key(new Date(e.start));
                (out[k] = out[k] || []).push(e)
            }
        }
        return out
    }
    readonly property var holidays: feed.holidays || ({})

    // ------------------------------------------------------------------ what's shown
    property date now: new Date()
    Timer { interval: 30000; running: cal.visible; repeat: true; onTriggered: cal.now = new Date() }
    property date selected: new Date()
    property date month: new Date(now.getFullYear(), now.getMonth(), 1)
    property int slide: 0                       // -1 / +1: the direction the month just moved
    function setMonth(y, m) {
        const next = new Date(y, m, 1)
        slide = next > month ? 1 : next < month ? -1 : 0
        month = next
        monthIn.restart()
    }
    // another month: its same day (the 31st is the 30th in April, and the 31st again in May), or today where today is
    property int dayWanted: 1
    function turn(by) {
        const m = new Date(month.getFullYear(), month.getMonth() + by, 1)
        const last = new Date(m.getFullYear(), m.getMonth() + 1, 0).getDate()
        const here = m.getFullYear() === now.getFullYear() && m.getMonth() === now.getMonth()
        selected = here ? new Date(now) : new Date(m.getFullYear(), m.getMonth(), Math.min(dayWanted, last))
        setMonth(m.getFullYear(), m.getMonth())
    }
    function pick(d) {
        selected = d
        dayWanted = d.getDate()
        if (d.getMonth() !== month.getMonth() || d.getFullYear() !== month.getFullYear()) setMonth(d.getFullYear(), d.getMonth())
    }
    function step(days) { const d = new Date(selected); d.setDate(d.getDate() + days); pick(d) }
    function today() { now = new Date(); pick(new Date(now)) }
    readonly property bool todayPicked: key(selected) === key(now)
    readonly property string shows: key(selected) + " in " + Qt.formatDate(month, "yyyy-MM")
    onShowsChanged: Qt.callLater(() => { if (cal && Shell.debug) console.warn("ATOM calendar shows", cal.shows) })
    function openSettings() { Shell.settings("atom_place") }

    // for a screen reader: "Friday, 25 December 2026, today, Christmas Day, 2 events"
    function dayName(d) {
        const k = key(d), n = (byDay[k] || []).length
        return [Region.date(d, "dddd, d MMMM yyyy"), k === key(now) ? "today" : "", holidays[k] || "", n ? n + (n === 1 ? " event" : " events") : ""].filter(w => w).join(", ")
    }
    onSelectedChanged: Reader.say(cal, dayName(selected))

    // the sheet calls this as the panel comes in: back to today, fresh data
    function enter() {
        today()
        sh.connectSource('python3 "$HOME/.config/plasma-rice/bin/agenda.py" >/dev/null #run')
        forceActiveFocus()
    }
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)
    Keys.onUpPressed: step(-7)
    Keys.onDownPressed: step(7)
    Keys.onPressed: event => {
        if (event.key === Qt.Key_PageUp) { turn(-1); event.accepted = true }
        else if (event.key === Qt.Key_PageDown) { turn(1); event.accepted = true }
        else if (event.key === Qt.Key_Home) { today(); event.accepted = true }
        else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && connect.visible) { openSettings(); event.accepted = true }
    }

    // ------------------------------------------------------------------ the month
    ColumnLayout {
        id: left
        x: cal.agendaFirst ? cal.agendaW + cal.u(28) : 0
        width: cal.gridW
        spacing: cal.u(8)

        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: cal.u(4)
            Text {
                text: Region.month(cal.month)
                color: cal.pal.fg
                font.family: Tokens.font.display
                font.weight: Font.DemiBold
                font.pixelSize: cal.u(21)
            }
            Text {
                Layout.leftMargin: cal.u(6)
                text: Qt.formatDate(cal.month, "yyyy")
                color: cal.pal.muted
                font.family: Tokens.font.display
                font.pixelSize: cal.u(21)
            }
            Item { Layout.fillWidth: true }
            Repeater {      // Today (only away from this month), previous, next
                model: [{ label: "Today", glyph: "", act: 0 }, { label: "", glyph: "chevron_left", act: -1 }, { label: "", glyph: "chevron_right", act: 1 }]
                delegate: Rectangle {
                    id: nav
                    required property var modelData
                    readonly property bool away: cal.month.getMonth() !== cal.now.getMonth() || cal.month.getFullYear() !== cal.now.getFullYear()
                    visible: modelData.act !== 0 || away
                    Accessible.role: Accessible.Button
                    Accessible.name: ["Previous month", "Today", "Next month"][modelData.act + 1]
                    Accessible.onPressAction: go()
                    function go() { if (modelData.act === 0) cal.today(); else cal.turn(modelData.act) }
                    implicitHeight: cal.u(30)
                    implicitWidth: modelData.label ? navText.implicitWidth + cal.u(20) : implicitHeight
                    radius: implicitHeight / 2
                    color: C.alpha(cal.pal.fg, navMouse.containsMouse ? 0.14 : 0.06)
                    Behavior on color { ColorAnimation { duration: Tokens.fast } }
                    Text {
                        id: navText
                        anchors.centerIn: parent
                        text: nav.modelData.label || nav.modelData.glyph
                        color: nav.modelData.label ? cal.pal.primary : cal.pal.fg
                        font.family: nav.modelData.label ? Tokens.font.ui : Tokens.font.icons
                        font.weight: Font.DemiBold
                        font.pixelSize: nav.modelData.label ? cal.u(12) : cal.u(18)
                    }
                    MouseArea {
                        id: navMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: nav.go()
                    }
                }
            }
        }

        Row {       // the week, from the region's first day on
            Repeater {
                model: Region.week(cal.firstDay)
                Text {
                    required property var modelData
                    width: cal.cell
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData.letter
                    Accessible.ignored: true        // (each day says its own)
                    color: modelData.weekend ? cal.pal.tertiary : cal.pal.muted
                    opacity: 0.8
                    font.family: Tokens.font.ui
                    font.weight: Font.DemiBold
                    font.pixelSize: cal.u(11)
                }
            }
        }

        Item {
            Layout.preferredWidth: cal.gridW
            Layout.preferredHeight: 6 * cal.cell
            clip: true
            Grid {
                id: days
                columns: 7
                opacity: 1
                transform: Translate { id: shift }
                // 42 days from the first day of the week the 1st is in
                readonly property date first: {
                    const d = new Date(cal.month), wd = (d.getDay() - cal.firstDay + 7) % 7
                    d.setDate(d.getDate() - wd)
                    return d
                }
                Repeater {
                    model: 42
                    delegate: Item {
                        id: day
                        required property int index
                        readonly property date date: { const d = new Date(days.first); d.setDate(d.getDate() + index); return d }
                        readonly property string k: cal.key(date)
                        readonly property bool inMonth: date.getMonth() === cal.month.getMonth()
                        readonly property bool isToday: k === cal.key(cal.now)
                        readonly property bool isSel: k === cal.key(cal.selected)
                        readonly property string holiday: cal.holidays[k] || ""
                        readonly property var evs: cal.byDay[k] || []
                        width: cal.cell
                        height: cal.cell
                        Accessible.role: Accessible.Button
                        Accessible.name: Reader.on ? cal.dayName(date) : ""
                        Accessible.onPressAction: cal.pick(date)
                        Rectangle {
                            anchors.centerIn: parent
                            width: cal.cell - cal.u(6); height: width; radius: width / 2
                            color: day.isToday ? cal.pal.primary
                                 : day.isSel ? C.alpha(cal.pal.primary, 0.16)
                                 : dm.containsMouse ? C.alpha(cal.pal.fg, 0.07) : "transparent"
                            border.width: day.isSel && !day.isToday ? 1.5 : 0
                            border.color: C.alpha(cal.pal.primary, 0.75)
                            Behavior on color { ColorAnimation { duration: Tokens.fast } }
                        }
                        Text {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: day.evs.length || day.holiday ? -cal.u(3) : 0
                            text: day.date.getDate()
                            color: day.isToday ? cal.pal.primaryInk
                                 : day.holiday ? cal.pal.tertiary
                                 : day.inMonth ? cal.pal.fg : cal.pal.muted
                            opacity: day.inMonth ? 1 : 0.45
                            font.family: Tokens.font.ui
                            font.weight: day.isToday || day.holiday ? Font.Bold : Font.Medium
                            font.pixelSize: cal.u(14)
                        }
                        Row {       // a dot per event (three at most), a ring for a holiday
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: parent.height / 2 + cal.u(7)
                            spacing: cal.u(3)
                            opacity: day.inMonth ? 1 : 0.45
                            Rectangle {
                                visible: !!day.holiday
                                width: cal.u(5); height: width; radius: width / 2
                                color: "transparent"
                                border.width: 1.2
                                border.color: day.isToday ? cal.pal.primaryInk : cal.pal.tertiary
                            }
                            Repeater {
                                model: Math.min(3, day.evs.length)
                                Rectangle {
                                    width: cal.u(5); height: width; radius: width / 2
                                    color: day.isToday ? cal.pal.primaryInk : cal.pal.primary
                                }
                            }
                        }
                        MouseArea {
                            id: dm
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: cal.pick(day.date)
                        }
                    }
                }
            }
            ParallelAnimation {
                id: monthIn
                NumberAnimation { target: shift; property: "x"; from: cal.slide * cal.u(36); to: 0; duration: Tokens.ms(380); easing.type: Tokens.grow }
                NumberAnimation { target: days; property: "opacity"; from: cal.slide ? 0.2 : 1; to: 1; duration: Tokens.base; easing.type: Tokens.enter }
            }
        }
    }

    // ------------------------------------------------------------------ the day's agenda
    Rectangle {
        x: (cal.agendaFirst ? cal.agendaW : cal.gridW) + cal.u(14)
        width: 1
        height: cal.height
        color: C.alpha(cal.pal.edge, Tokens.alpha.outline)
    }
    ColumnLayout {
        id: right
        x: cal.agendaFirst ? 0 : cal.gridW + cal.u(28)
        width: cal.agendaW
        height: cal.height
        spacing: cal.u(10)

        Text {
            text: cal.todayPicked ? "Today" : Region.date(cal.selected, "dddd")
            color: cal.pal.primary
            font.family: Tokens.font.ui
            font.weight: Font.DemiBold
            font.pixelSize: cal.u(12)
            font.letterSpacing: 0.6
            font.capitalization: Font.AllUppercase
        }
        Text {
            Layout.topMargin: -cal.u(6)
            text: Region.date(cal.selected, "d MMMM")
            color: cal.pal.fg
            font.family: Tokens.font.display
            font.weight: Font.Light
            font.pixelSize: cal.u(30)
        }
        Row {           // its weather
            visible: !!cal.weather
            Layout.topMargin: -cal.u(4)
            spacing: cal.u(8)
            Text { anchors.verticalCenter: parent.verticalCenter; text: cal.weather ? cal.weather.icon : ""; color: cal.pal.fgDim; font.family: Tokens.font.icons; font.pixelSize: cal.u(18) }
            Text { anchors.verticalCenter: parent.verticalCenter; text: cal.weather ? cal.weather.words : ""; color: cal.pal.fgDim; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: cal.u(13) }
        }
        Rectangle {     // its holiday
            visible: !!cal.holidays[cal.key(cal.selected)]
            Layout.fillWidth: true
            implicitHeight: cal.u(34)
            radius: Tokens.radius.md
            color: C.alpha(cal.pal.tertiary, 0.14)
            border.width: 1
            border.color: C.alpha(cal.pal.tertiary, 0.4)
            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: cal.u(12)
                spacing: cal.u(8)
                Text { anchors.verticalCenter: parent.verticalCenter; text: "celebration"; color: cal.pal.tertiary; font.family: Tokens.font.icons; font.pixelSize: cal.u(17) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: cal.holidays[cal.key(cal.selected)] || ""
                    color: cal.pal.fg
                    font.family: Tokens.font.ui
                    font.weight: Font.DemiBold
                    font.pixelSize: cal.u(13)
                }
            }
        }

        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: cal.u(8)
            model: cal.byDay[cal.key(cal.selected)] || []
            boundsBehavior: Flickable.StopAtBounds
            delegate: Rectangle {
                id: ev
                required property var modelData
                readonly property bool past: !modelData.allDay && new Date(modelData.end) < cal.now
                width: list.width
                implicitHeight: evCol.implicitHeight + cal.u(18)
                radius: Tokens.radius.md
                color: C.alpha(cal.pal.fg, 0.05)
                border.width: 1
                border.color: C.alpha(cal.pal.edge, Tokens.alpha.outline)
                opacity: past ? 0.5 : 1
                Rectangle {     // the event's colour along its left edge
                    x: cal.u(8); width: cal.u(3); radius: width / 2
                    anchors.verticalCenter: parent.verticalCenter
                    height: parent.height - cal.u(18)
                    color: cal.pal.primary
                }
                Column {
                    id: evCol
                    x: cal.u(20)
                    width: parent.width - cal.u(30)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: cal.u(2)
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: (ev.modelData.allDay ? "All day"
                            : Region.time(new Date(ev.modelData.start)) + " – " + Region.time(new Date(ev.modelData.end)))
                            + (cal.feeds.length > 1 && ev.modelData.calendar ? "  ·  " + ev.modelData.calendar : "")
                        color: cal.pal.fgSmall
                        font.family: Tokens.font.ui
                        font.weight: Font.DemiBold
                        font.pixelSize: cal.u(11)
                    }
                    Text {
                        width: parent.width
                        text: ev.modelData.title
                        color: cal.pal.fg
                        elide: Text.ElideRight
                        font.family: Tokens.font.ui
                        font.weight: Font.DemiBold
                        font.pixelSize: cal.u(14)
                    }
                    Text {
                        visible: !!ev.modelData.location
                        width: parent.width
                        text: ev.modelData.location
                        color: cal.pal.fgSmall
                        elide: Text.ElideRight
                        font.family: Tokens.font.ui
                        font.pixelSize: cal.u(12)
                    }
                }
            }
            // nothing planned (and how to connect the calendar, until it is)
            Column {
                anchors.centerIn: parent
                visible: list.count === 0
                spacing: cal.u(6)
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "event_available"
                    color: C.alpha(cal.pal.fg, 0.25)
                    font.family: Tokens.font.icons
                    font.pixelSize: cal.u(34)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: "Nothing planned"
                    color: cal.pal.fgSmall
                    font.family: Tokens.font.ui
                    font.pixelSize: cal.u(13)
                }
                Text {      // a calendar that can't be read right now: the day may not be as empty as it looks
                    readonly property var off: cal.feeds.filter(f => !f.ok)
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: off.length > 0
                    width: cal.agendaW - cal.u(20)
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: off.map(f => f.name).join(", ") + " can't be read right now"
                    color: cal.pal.fgSmall
                    font.family: Tokens.font.ui
                    font.pixelSize: cal.u(12)
                }
                Item { width: 1; height: cal.u(4); visible: connect.visible }
                Push {
                    id: connect
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: cal.known && cal.feeds.length === 0 && list.count === 0
                    pal: cal.pal; ui: cal.ui
                    icon: "add"
                    text: "Connect a calendar"
                    onClicked: cal.openSettings()
                }
            }
        }

        // what's next (on today)
        Rectangle {
            id: nextUp
            readonly property var next: {
                const t = cal.now
                for (const e of (cal.feed.events || [])) {
                    const s = e.allDay ? cal.dayOf(e.start) : new Date(e.start)
                    if (!e.allDay && s > t) return e
                }
                return null
            }
            readonly property string when: {
                if (!next) return ""
                const s = new Date(next.start), mins = Math.round((s - cal.now) / 60000)
                if (mins < 60) return "In " + Math.max(1, mins) + " min"
                if (cal.key(s) === cal.key(cal.now)) return "At " + Region.time(s)
                const tm = new Date(cal.now); tm.setDate(tm.getDate() + 1)
                if (cal.key(s) === cal.key(tm)) return "Tomorrow " + Region.time(s)
                return Region.date(s, "ddd d") + ", " + Region.time(s)
            }
            visible: cal.todayPicked && next !== null
            Layout.fillWidth: true
            implicitHeight: cal.u(40)
            radius: height / 2
            color: C.alpha(cal.pal.primary, 0.12)
            border.width: 1
            border.color: C.alpha(cal.pal.primary, 0.35)
            Row {
                anchors.verticalCenter: parent.verticalCenter
                x: cal.u(14)
                spacing: cal.u(8)
                Text { anchors.verticalCenter: parent.verticalCenter; text: "schedule"; color: cal.pal.primary; font.family: Tokens.font.icons; font.pixelSize: cal.u(17) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: cal.agendaW - cal.u(60)
                    elide: Text.ElideRight
                    text: nextUp.next ? nextUp.when + "  ·  " + nextUp.next.title : ""      // the when first: the title may be cut
                    color: cal.pal.fg
                    font.family: Tokens.font.ui
                    font.weight: Font.DemiBold
                    font.pixelSize: cal.u(12)
                }
            }
        }
    }
}
