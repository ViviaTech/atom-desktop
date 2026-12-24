import QtQuick
import "../../Rice/Region.js" as Region

// What every face of the lock screen starts from (qml/AtomLock/README.md has the contract): what it's given, and what
// each of them works out of that.
Item {
    id: face
    // ---- given by whoever shows the face: the lock screen (wallpapers/com.viviatech.lock) or a card on the Theme page
    property var d: null                // this screen: w, h, primary, places, masks (atom/lock.py screen_data)
    property var weather: ({})          // temp, sky, at (seconds)
    property date now: new Date()       // every second
    property bool away: true            // nobody's at it: the time shows; false: Plasma's prompt is up
    property bool still: false          // no motion: everything in its place at once
    property bool small: false          // drawn as a small card: its pictures needn't be sharp

    // ---- what it makes of it
    property string id_: ""              // the face's name in `places` and `masks`
    readonly property var place: d && d.places && d.places[id_] ? d.places[id_] : null
    readonly property string near: d && d.masks && d.masks[id_] ? d.masks[id_] : ""     // the foreground's mask
    readonly property bool tall: height > width
    readonly property real u: Math.max(0.6, (tall ? width * 0.76 : Math.min(height, width * 0.5625)) / 1252)    // a design px
    function inkFor(name) { return name === "dark" ? "#15171c" : "#f6f8fa" }
    readonly property color ink: inkFor(place ? place.ink : "light")
    readonly property color accent: d ? d.primary : "#8ab4f8"

    readonly property string hh: Region.hours(now, true)      // (always two digits: the faces place them)
    readonly property string mm: Region.minutes(now)
    readonly property string date: Region.date(now, tall ? "ddd · d MMMM" : "dddd · d MMMM")
    readonly property bool fresh: weather && weather.temp !== undefined && now.getTime() / 1000 - (weather.at || 0) < 10800
    readonly property string sky: fresh ? Region.temp(weather.temp) + "° " + (weather.sky || "") : ""

    readonly property bool debug: !!(d && d.debug)      // (tools/nested/test-lock.sh)
    onAwayChanged: if (debug) console.warn("ATOM lock", id_, Screen.name, away ? "away" : "prompt")
    onComeChanged: if (debug && come === 1) console.warn("ATOM lock", id_, Screen.name, "there", hh + mm)

    // the calm way in (once, as the face comes up)
    property real come: still ? 1 : 0
    readonly property int comeMs: 2000
    NumberAnimation on come { running: !face.still; from: 0; to: 1; duration: face.comeMs }
    function eased(from, to) {          // the way in's part between two shares of it, eased (cubic-bezier .16,1,.3,1 or so)
        const t = Math.max(0, Math.min(1, (come - from) / (to - from)))
        return 1 - Math.pow(1 - t, 4)
    }
}
