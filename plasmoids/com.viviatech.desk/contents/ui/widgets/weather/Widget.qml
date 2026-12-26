import QtQuick
import Atom
import Rice

// How it is outside, and how it goes on: the next hours or the next days (the option `span`).
DeskWidget {
    id: sky
    readonly property var weather: desk ? desk.weather : null
    readonly property var now_: weather && weather.now ? weather.now : null
    readonly property bool week: options.span === "week"
    readonly property bool old: !!weather && !!desk.now && desk.now.getTime() / 1000 - (weather.updated || 0) > 10800
    shown: !!now_ && now_.temp !== undefined
    words: [first, ahead]
    // (what comes after the first day)
    readonly property var next: !weather ? [] : week
        ? (weather.days || []).slice(1).map(d => {
              const p = String(d.date).split("-"), day = new Date(+p[0], +p[1] - 1, +p[2])
              return { over: Region.date(day, "ddd"), code: d.code, day: true, temp: d.hi, low: d.lo }
          })
        : (weather.hours || []).map(h => ({ over: Region.hour(h.h), code: h.code, day: h.day, temp: h.temp }))

    component Words: Text { color: sky.ink; font.family: Tokens.font.ui; elide: Text.ElideRight }

    Row {
        id: first
        x: (parent.width - width) * sky.lean
        layoutDirection: sky.toRight ? Qt.RightToLeft : Qt.LeftToRight
        height: 66 * sky.u
        spacing: 14 * sky.u
        Text {
            objectName: "temp"
            anchors.verticalCenter: parent.verticalCenter
            text: sky.now_ ? Region.temp(sky.now_.temp) + "°" : ""
            color: sky.ink
            font { family: Tokens.font.display; weight: Font.Light; pixelSize: Math.round(62 * sky.u); letterSpacing: -2 * sky.u; features: ({ "tnum": 1 }) }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: sky.now_ ? Sky.icon(sky.now_.code, sky.now_.day) : ""
            color: sky.accent
            font { family: Tokens.font.icons; pixelSize: Math.round(38 * sky.u) }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3 * sky.u
            Words {
                anchors.right: sky.toRight ? parent.right : undefined
                text: sky.now_ ? Sky.word(sky.now_.code) : ""
                font { weight: Font.DemiBold; pixelSize: Math.round(17 * sky.u) }
            }
            Words {
                objectName: "about"
                anchors.right: sky.toRight ? parent.right : undefined
                text: !sky.now_ ? "" : sky.old ? "As it was at " + Region.time(new Date(sky.weather.updated * 1000))
                    : Region.temp(sky.weather.hi) + "° / " + Region.temp(sky.weather.lo) + "°   ·   feels " + Region.temp(sky.now_.feels) + "°"
                color: sky.inkDim
                font { pixelSize: Math.round(13.5 * sky.u); features: ({ "tnum": 1 }) }
            }
        }
    }
    Row {
        id: ahead
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: (sky.week ? 82 : 72) * sky.u
        Repeater {
            model: sky.next.length
            Column {
                id: one
                required property int index
                readonly property var at: sky.next[index] || ({})
                width: ahead.width / Math.max(1, sky.next.length)
                spacing: 4 * sky.u
                Words {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: one.at.over || ""
                    color: sky.inkDim
                    font.pixelSize: Math.round(12.5 * sky.u)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: one.at.code === undefined ? "" : Sky.icon(one.at.code, one.at.day)
                    color: sky.accent
                    font { family: Tokens.font.icons; pixelSize: Math.round(23 * sky.u) }
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 5 * sky.u
                    Words { text: one.at.temp === undefined ? "" : Region.temp(one.at.temp) + "°"; font { weight: Font.DemiBold; pixelSize: Math.round(14 * sky.u); features: ({ "tnum": 1 }) } }
                    Words { visible: one.at.low !== undefined; text: visible ? Region.temp(one.at.low) + "°" : ""; color: sky.inkDim; font { pixelSize: Math.round(14 * sky.u); features: ({ "tnum": 1 }) } }
                }
            }
        }
    }
}
