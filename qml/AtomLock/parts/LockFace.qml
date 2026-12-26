import QtQuick
import "Region.js" as Region      // (a link to Rice's: neither the lock screen nor an added face has a path to it)

// What every face of the clock starts from, on the lock screen and on the desktop (qml/AtomLock/README.md has the contract): what
// it's given, and what each of them works out of that.
Item {
    id: face
    // ---- given by whoever shows the face: the lock screen (wallpapers/com.viviatech.lock), the desktop
    // (plasmoids/com.viviatech.desk widgets/clock) or a card on the Customize page
    property var d: null                // this screen and its place on it: w, h, primary, place, near, options, size, hours ("12", "24", the region's) (atom/faces.py)
    property var weather: ({})          // temp, sky, at (seconds)
    property date now: new Date()       // every second
    property bool away: true            // nobody's at it: the time shows; false: Plasma's prompt is up
    property bool still: false          // no motion: everything in its place at once
    property bool small: false          // drawn as a small card: its pictures needn't be sharp
    // ---- on the desktop only
    property bool desk: false           // it stands on the desktop: nothing is dimmed, `now` comes once a minute
    property string dateStyle: "auto"   // the date: "auto" (whole; short on a portrait screen), "short", "long", "off"
    property string aside: ""           // more for the weather's line (what's playing)
    property var notice: null           // a module's message under it: { text, color }

    // ---- what it says of itself, for the desktop
    property rect bounds: Qt.rect(0, 0, width, height)      // where it draws, at most: the window is no larger. Never bound
                                                            // to something that moves or changes with the time
    property rect perch: Qt.rect(0, 0, 0, 0)                // what a figure can stand on: the top of a digit
    property Item noticeItem: null                          // where the message is (clicks go to it)

    // ---- what it makes of it
    property string id_: ""             // (nothing reads it any more; a face made for Atom 2.0's betas may still say it)
    readonly property var place: d && d.place ? d.place : null          // where it goes in the wallpaper
    readonly property real lean: !place || place.align === "left" ? 0 : place.align === "right" ? 1 : 0.5      // the side its words go by: x: (width - row.width) * lean
    readonly property var options: (d && d.options) || ({})     // what it has to set (its addon.json), as it's set
    readonly property string near: (d && d.near) || ""     // what's near in the picture and stands in front of it: a mask
    readonly property bool tall: height > width
    readonly property real u: Math.max(0.6, (tall ? width * 0.76 : Math.min(height, width * 0.5625)) / 1252) * ((d && d.size) || 1)    // a design px
    function inkFor(name) { return name === "dark" ? "#15171c" : "#f6f8fa" }
    readonly property color ink: inkFor(place ? place.ink : "light")
    readonly property color accent: d ? d.primary : "#8ab4f8"

    readonly property string hh: Region.hours(now, true, d && d.hours)      // (always two digits: the faces place them)
    readonly property string mm: Region.minutes(now)
    readonly property string date: dateStyle === "off" ? ""
        : Region.date(now, dateStyle === "short" ? "ddd · d MMM" : tall && dateStyle !== "long" ? "ddd · d MMMM" : "dddd · d MMMM")
    readonly property bool fresh: weather && weather.temp !== undefined && now.getTime() / 1000 - (weather.at || 0) < 10800
    readonly property string sky: fresh ? Region.temp(weather.temp) + "° " + (weather.sky || "") : ""
    readonly property string line: [sky, aside].filter(s => s !== "").join("   ·   ")

    readonly property bool debug: !!(d && d.debug)      // (tools/nested/test-lock.sh)
    onAwayChanged: if (debug) console.warn("ATOM lock", d.face, Screen.name, away ? "away" : "prompt")
    onComeChanged: if (debug && come === 1) console.warn("ATOM lock", d.face, Screen.name, "there", hh + mm)

    // a rectangle with room round it, on whole pixels of the screen
    function roomy(r, by) {
        const x0 = Math.max(0, Math.floor(r.x - by)), y0 = Math.max(0, Math.floor(r.y - by))
        return Qt.rect(x0, y0, Math.min(width, Math.ceil(r.x + r.width + by)) - x0, Math.min(height, Math.ceil(r.y + r.height + by)) - y0)
    }
    function both(a, b) {
        const x0 = Math.min(a.x, b.x), y0 = Math.min(a.y, b.y)
        return Qt.rect(x0, y0, Math.max(a.x + a.width, b.x + b.width) - x0, Math.max(a.y + a.height, b.y + b.height) - y0)
    }

    // the calm way in (once, as the face comes up)
    property real come: still ? 1 : 0
    readonly property int comeMs: 2000
    NumberAnimation on come { running: !face.still; from: 0; to: 1; duration: face.comeMs }
    function eased(from, to) {          // the way in's part between two shares of it, eased (cubic-bezier .16,1,.3,1 or so)
        const t = Math.max(0, Math.min(1, (come - from) / (to - from)))
        return 1 - Math.pow(1 - t, 4)
    }
}
