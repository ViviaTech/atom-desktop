import QtQuick
import Atom
import Rice

// Something on the desktop. It fills its place, which Atom found in the wallpaper or somebody chose, and is handed what's in
// qml/Atom/desk/DeskWidget.qml: `ink` reads there, `u` is a design pixel, `lean` the side the words go by. What's behind it, its
// shadow, the figures on it, coming and going: Atom does all that around it. (docs/ADDONS.md, "On the desktop")
DeskWidget {
    id: countdown
    readonly property var day: /^\d\d?-\d\d?$/.test(options.day) ? options.day.split("-").map(Number) : null
    readonly property int days: {
        if (!day) return -1
        const now = desk.now, today = new Date(now.getFullYear(), now.getMonth(), now.getDate())
        let then = new Date(now.getFullYear(), day[0] - 1, day[1])
        if (then < today) then = new Date(now.getFullYear() + 1, day[0] - 1, day[1])
        return Math.round((then - today) / 86400000)        // (a day with 23 hours in it is one too)
    }

    shown: days >= 0                                        // nothing to count: nothing there
    line: !shown ? "" : days === 0 ? options.what + " is today" : days + (days === 1 ? " day to " : " days to ") + options.what     // for a clock's line
    words: [number, what]                                   // what a shade goes round, where the picture is busy
    plate: Qt.rect(all.x, 0, all.width, height)             // ... and a plate of glass
    perches: [Qt.rect(all.x + number.x, number.height * 0.2, number.width, number.height * 0.7)]        // where a figure can sit

    Column {
        id: all
        x: (parent.width - width) * countdown.lean
        Text {
            id: number
            x: (all.width - width) * countdown.lean
            text: countdown.days > 0 ? countdown.days : "Today"
            color: countdown.ink
            font { family: Tokens.font.display; weight: Font.Light; pixelSize: Math.round(82 * countdown.u); features: ({ "tnum": 1 }) }
        }
        Text {
            id: what
            x: (all.width - width) * countdown.lean
            width: Math.min(implicitWidth, countdown.width)
            elide: Text.ElideRight
            text: countdown.days > 0 ? (countdown.days === 1 ? "day to " : "days to ") + countdown.options.what : countdown.options.what
            color: countdown.inkDim
            font { family: Tokens.font.ui; weight: Font.Medium; pixelSize: Math.round(17 * countdown.u) }
        }
    }
}
