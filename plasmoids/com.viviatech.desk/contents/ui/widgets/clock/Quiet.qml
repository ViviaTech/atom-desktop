import QtQuick
import QtQuick.Layouts
import Atom
import Rice

// The quiet clock: the time in two weights with the colon in the accent, the date spaced out, one line for the weather, the look's
// name and what's playing, a message of a figure's, and the next hours of weather while the pointer is on it.
//
// As its place says (atom/faces.py quiet(), which measures the picture by these very shares of the box):
//   `stacked`                on a portrait screen the hours stand over the minutes, with the short date
//   `arrangement` "depth"    it stands behind something near: the date and the line go over the time, whose lower part that covers
// On a small screen what doesn't fit goes, in this order: the hours of weather, the line, the message, the date (`kept`). The
// message hides while the pointer is there, so the hours can have its room.
Item {
    id: quiet
    required property DeskWidget clock
    property var place: ({})
    readonly property bool stacked: !!place.stacked
    readonly property bool behind: place.arrangement === "depth" && !stacked
    readonly property int timeSize: Math.round(height * (stacked ? 0.27 : 0.36))
    readonly property int dateSize: Math.max(10, Math.round(height * (stacked ? 0.045 : 0.062)))
    readonly property int statusSize: Math.max(10, Math.round(height * (stacked ? 0.042 : 0.058)))
    // room for the shadow inside: on fractional scales the compositor stretches a window's last pixel column
    readonly property real pad: Math.round(Math.max(Math.min(width, height) * 0.07, 30))
    readonly property int side: clock.toRight ? Qt.AlignRight : clock.lean ? Qt.AlignHCenter : Qt.AlignLeft
    readonly property string dateStyle: clock.options.date || "auto"
    readonly property var weather: clock.desk.weather
    readonly property var notice: clock.notice

    // ---- for the widget: what it says of itself
    readonly property list<Item> words: [digits, date, message, line, hours]
    readonly property real cutFrom: behind ? time.y : 0
    readonly property var perches: (stacked ? [hh] : [mm, hh]).map(it => Qt.rect(time.x + it.x, time.y + it.y + Math.round(timeSize * 0.2), it.width, Math.round(timeSize * 0.7)))

    // (all it fills, whatever of it shows just now: a plate goes round that)
    readonly property rect filled: {
        const wide = Math.max(time.width, info.implicitWidth), top_ = Math.min(digits.y, date.visible ? info.y : digits.y)
        const low = Math.max(digits.y + digits.height, info.y + info.implicitHeight + (hours.visible || message.visible || !keeps("hours") ? 0 : hours.implicitHeight + hours.Layout.topMargin))
        return Qt.rect(pad + (width - 2 * pad - wide) * clock.lean, top_, wide, low - top_)
    }

    // ---- what fits below the time (or, behind something, over it)
    readonly property real over: Math.round(height * (stacked ? 0.14 : 0.2))          // the room over the time
    readonly property real tuck: dateStyle === "off" ? 0 : Math.round(timeSize * (stacked ? 0.04 : 0.1))      // (the digits end above their line's end)
    readonly property var kept: {
        const room = behind ? Math.round(height * 0.34) : height - over - time.implicitHeight + tuck - Math.round(height * 0.03)
        const says = notice ? message.implicitHeight + message.Layout.topMargin : 0
        const next = hours.implicitHeight > 0 ? hours.implicitHeight + hours.Layout.topMargin : 0
        // [row, the room it takes]: the hours show only while the message hides, so they need only what its room leaves
        const rows = [["date", dateStyle !== "off" ? date.implicitHeight : 0], ["message", says], ["line", line.implicitHeight + line.Layout.topMargin],
                      ["hours", next > 0 ? Math.max(1, next - says) : 0]].filter(r => r[1] > 0)
        let n = rows.length, sum = rows.reduce((all, r) => all + r[1], 0)
        while (n > 0 && sum > room) sum -= rows[--n][1]
        return rows.slice(0, n).map(r => r[0])
    }
    function keeps(row) { return kept.indexOf(row) >= 0 }

    // ---- the time: HH:mm in a row, or the hours over the minutes
    Grid {
        id: time
        x: quiet.pad + (parent.width - 2 * quiet.pad - width) * quiet.clock.lean
        y: quiet.behind ? Math.round(quiet.height * 0.55) : quiet.over
        columns: quiet.stacked ? 1 : 3
        rowSpacing: -Math.round(quiet.timeSize * 0.3)
        horizontalItemAlignment: quiet.clock.toRight ? Grid.AlignRight : quiet.clock.lean ? Grid.AlignHCenter : Grid.AlignLeft
        component Part: Text { color: quiet.clock.ink; font { family: Tokens.font.display; pixelSize: quiet.timeSize } }
        Part { id: hh; text: Region.hours(quiet.clock.desk.now); font.weight: Font.Bold }
        Part { visible: !quiet.stacked; text: ":"; color: quiet.clock.accent; font.weight: Font.Light }
        Part { id: mm; text: Region.minutes(quiet.clock.desk.now); font.weight: Font.ExtraLight }
    }
    Item { id: digits; x: time.x; y: time.y + Math.round(quiet.timeSize * 0.16); width: time.width; height: time.height - Math.round(quiet.timeSize * 0.16) }

    ColumnLayout {
        id: info
        x: quiet.pad; width: parent.width - 2 * quiet.pad
        y: quiet.behind ? Math.round(quiet.height * 0.12) : quiet.over + time.height - (date.visible ? quiet.tuck : 0)
        spacing: 0
        Text {
            id: date
            readonly property string full: Region.date(quiet.clock.desk.now, "dddd  ·  d MMMM").toUpperCase()
            readonly property string brief: Region.date(quiet.clock.desk.now, "ddd  ·  d MMM").toUpperCase()
            visible: quiet.keeps("date")
            Layout.alignment: quiet.side
            // the short one on a stacked clock, and wherever the full one doesn't fit
            text: quiet.dateStyle === "short" || (quiet.dateStyle === "auto" && quiet.stacked) || fullMetrics.advanceWidth > info.width ? brief : full
            color: quiet.clock.inkDim
            font { family: Tokens.font.ui; weight: Font.DemiBold; pixelSize: quiet.dateSize; letterSpacing: quiet.dateSize * 0.32 }
            TextMetrics { id: fullMetrics; font: date.font; text: date.full }
        }
        Row {
            id: line
            visible: quiet.keeps("line")
            Layout.alignment: quiet.side
            Layout.maximumWidth: info.width
            Layout.topMargin: Math.round(quiet.height * (quiet.stacked ? 0.025 : 0.035))
            spacing: Math.round(quiet.statusSize * 0.5)
            Text {
                visible: !!quiet.weather
                anchors.verticalCenter: parent.verticalCenter
                text: quiet.weather ? Sky.icon(quiet.weather.now.code, quiet.weather.now.day) : ""
                color: quiet.clock.accent
                font { family: Tokens.font.icons; pixelSize: Math.round(quiet.statusSize * 1.35) }
            }
            Text {
                objectName: "line"
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, info.width - quiet.statusSize * 2.2)
                elide: Text.ElideRight
                text: [quiet.weather ? Region.temp(quiet.weather.now.temp) + "°  " + Sky.word(quiet.weather.now.code) : "", quiet.clock.desk.theme || "", quiet.clock.aside]
                      .filter(s => s !== "").join("   ·   ")
                color: quiet.clock.ink
                font { family: Tokens.font.ui; weight: Font.Medium; pixelSize: quiet.statusSize }
            }
        }
        Text {
            id: message
            readonly property bool wraps: !!(quiet.notice && quiet.notice.wrap)
            visible: !!quiet.notice && !quiet.clock.hovered && quiet.keeps("message")
            Layout.alignment: quiet.side
            Layout.fillWidth: wraps
            Layout.maximumWidth: info.width
            Layout.topMargin: Math.round(quiet.height * (wraps ? 0.02 : 0.045))
            horizontalAlignment: quiet.clock.side
            wrapMode: wraps ? Text.WordWrap : Text.NoWrap
            maximumLineCount: wraps ? 2 : 1
            elide: Text.ElideRight
            text: quiet.notice ? quiet.notice.text : ""
            color: quiet.notice && quiet.notice.color ? quiet.notice.color : quiet.clock.accent
            font { family: Tokens.font.ui; weight: Font.DemiBold; pixelSize: quiet.statusSize }
            MouseArea {
                anchors.fill: parent
                enabled: !!(quiet.notice && quiet.notice.onClick)
                cursorShape: Qt.PointingHandCursor
                onClicked: quiet.notice.onClick()
            }
        }
        // the next hours, while the pointer is there
        Row {
            id: hours
            Layout.alignment: quiet.side
            Layout.topMargin: Math.round(quiet.height * 0.045)
            spacing: Math.round(quiet.statusSize * 1.1)
            opacity: quiet.clock.hovered && quiet.weather && quiet.keeps("hours") ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: Tokens.base; easing.type: Tokens.enter } }
            Repeater {
                model: quiet.weather ? quiet.weather.hours.slice(0, info.width < quiet.statusSize * 30 ? (info.width < quiet.statusSize * 20 ? 3 : 4) : 6) : []
                Row {
                    id: hour
                    required property var modelData
                    spacing: Math.round(quiet.statusSize * 0.3)
                    component Bit: Text { anchors.verticalCenter: parent.verticalCenter; font.family: Tokens.font.ui }
                    Bit { text: Region.hour(hour.modelData.h); color: quiet.clock.inkDim; font.pixelSize: Math.round(quiet.statusSize * 0.85) }
                    Bit { text: Sky.icon(hour.modelData.code, hour.modelData.day); color: quiet.clock.accent; font.family: Tokens.font.icons; font.pixelSize: Math.round(quiet.statusSize * 1.15) }
                    Bit { text: Region.temp(hour.modelData.temp) + "°"; color: quiet.clock.ink; font.weight: Font.DemiBold; font.pixelSize: Math.round(quiet.statusSize * 0.9) }
                }
            }
        }
    }
}
