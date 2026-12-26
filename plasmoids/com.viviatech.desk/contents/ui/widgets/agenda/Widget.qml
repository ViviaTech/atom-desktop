import QtQuick
import QtCore
import Atom
import Rice

// What's next in the calendars (Atom Settings, Weather & calendar), and the holidays: today's, three days' or a week's (the option
// `days`), day by day from now on, as many as there's room for. Data: ~/.cache/rice/calendar.json (bin/agenda.py).
DeskWidget {
    id: agenda
    words: [list]
    plate: Qt.rect(0, 0, width, Math.min(height, list.height))
    readonly property int span: ({ today: 1, week: 7 })[options.days] || 3
    WatchedJson {
        id: file
        active: !agenda.still
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.cache/rice/calendar.json"
    }
    readonly property var feed: file.value || ({})
    // it's fetched again every quarter of an hour at most, whoever asks (the taskbar's clock does too)
    RiceShell { id: sh }
    Timer {
        interval: 15 * 60000; running: agenda.awake && !agenda.still; repeat: true; triggeredOnStart: true
        onTriggered: {
            if (Date.now() - Shell.lastAgendaAt < 60000) return
            Shell.lastAgendaAt = Date.now()
            sh.connectSource('python3 "$HOME/.config/plasma-rice/bin/agenda.py" >/dev/null #run')
        }
    }

    function key(d) { return Qt.formatDate(d, "yyyy-MM-dd") }
    function dayOf(iso) { const p = iso.split("-"); return new Date(+p[0], +p[1] - 1, +p[2]) }
    // [{ day: "Today" | "Tomorrow" | "Monday", what: [{ when, title, soon }] }], the days with something on
    readonly property var days: {
        const out = [], now = desk.now, today = dayOf(key(now))
        for (let i = 0; i < span; i++) {
            const d = new Date(today.getFullYear(), today.getMonth(), today.getDate() + i), k = key(d), what = []
            const free = (feed.holidays || {})[k]
            if (free) what.push({ when: "", title: free, holiday: true })
            for (const e of feed.events || []) {
                if (e.allDay) { if (e.start <= k && (k < e.end || k === e.start)) what.push({ when: "", title: e.title }) }
                else {
                    const start = new Date(e.start), end = new Date(e.end)
                    if (key(start) === k && end >= now) what.push({ when: Region.time(start), title: e.title, on: start <= now })
                }
            }
            if (what.length) out.push({ day: i === 0 ? "Today" : i === 1 ? "Tomorrow" : Region.date(d, "dddd"), what: what })
        }
        return out
    }
    // the rows there's room for: a day's name, what's on it
    readonly property real high: 25 * u
    readonly property real over: 29 * u         // a day's name, with the room over it
    readonly property var rows: {
        const out = [], all = days.reduce((n, d) => n + d.what.length, 0)
        let y = 0, said = 0
        for (const d of days) {
            if (y + over + high > height + 1) break
            out.push({ head: d.day })
            y += over
            for (const w of d.what) {
                if (y + high > height + 1) break
                out.push(w); said++
                y += high
            }
        }
        if (said < all && said) out[out.length - 1] = { more: all - said + 1 }
        return out
    }
    readonly property bool nothing: file.answered && !rows.length
    // with nothing on: the first thing after that, if it's known
    readonly property string next: {
        if (!nothing) return ""
        const from = desk.now, k = key(from), some = []
        for (const d in feed.holidays || {}) if (d > k) some.push([d, feed.holidays[d]])
        for (const e of feed.events || []) if (e.start.slice(0, 10) > k) some.push([e.start.slice(0, 10), e.title])
        const first = some.sort((a, b) => a[0] < b[0] ? -1 : 1)[0]
        return first ? "Next: " + first[1] + ", " + Region.date(dayOf(first[0]), "d MMMM") : ""
    }

    Column {
        id: list
        width: parent.width
        spacing: agenda.nothing ? 5 * agenda.u : 0
        component Line: Text {
            width: list.width
            visible: text !== ""
            horizontalAlignment: agenda.side
            elide: Text.ElideRight
            color: agenda.ink
            font { family: Tokens.font.ui; pixelSize: Math.round(15 * agenda.u) }
        }
        Line { text: !agenda.nothing ? "" : "Nothing planned " + (agenda.span === 1 ? "today" : agenda.span === 7 ? "this week" : "for three days") }
        Line { text: agenda.next; color: agenda.inkDim }
        Repeater {
            model: agenda.rows
            Item {
                id: row
                required property var modelData
                readonly property bool head: modelData.head !== undefined
                width: list.width; height: head ? agenda.over : agenda.high
                Text {
                    visible: row.head
                    width: parent.width
                    anchors { bottom: parent.bottom; bottomMargin: 6 * agenda.u }
                    horizontalAlignment: agenda.side
                    text: row.head ? row.modelData.head.toUpperCase() : ""
                    color: agenda.inkDim
                    font { family: Tokens.font.ui; weight: Font.DemiBold; pixelSize: Math.max(9, Math.round(11.5 * agenda.u)); letterSpacing: 2 * agenda.u }
                }
                Row {
                    visible: !row.head
                    x: (parent.width - width) * agenda.lean
                    anchors.verticalCenter: parent.verticalCenter
                    layoutDirection: agenda.toRight ? Qt.RightToLeft : Qt.LeftToRight
                    spacing: 10 * agenda.u
                    Text {
                        id: when
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text !== ""
                        text: row.modelData.when || ""
                        color: agenda.accent
                        font { family: Tokens.font.ui; weight: Font.DemiBold; pixelSize: Math.round(14 * agenda.u); features: ({ "tnum": 1 }) }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, row.width - (when.visible ? when.width + parent.spacing : 0))
                        elide: Text.ElideRight
                        text: row.modelData.more ? "+ " + row.modelData.more + " more" : row.modelData.title || ""
                        color: row.modelData.more ? agenda.inkDim : agenda.ink
                        font { family: Tokens.font.ui; weight: row.modelData.on ? Font.DemiBold : Font.Normal; pixelSize: Math.round(15 * agenda.u) }
                    }
                }
            }
        }
    }
}
