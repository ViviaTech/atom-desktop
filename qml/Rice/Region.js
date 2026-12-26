.pragma library
// Dates, times and temperatures as this region writes them (Settings > Region & Language: Qt's locale), with the names of
// days and months in the language the desktop speaks (they stand among Atom's own words: an English desktop in Portugal
// says "Thursday 24 December", not "quinta-feira").
//
//   Region.time(d)                       14:05, 2:05 PM
//   Region.time(d, true)                 14:05:09, 2:05:09 PM
//   Region.clock(d)                      the same without AM/PM, where there's no room for it (14:05, 2:05)
//   Region.hours(d), minutes(d)          the two halves of a big clock; hours(d, true): always two digits
//   Region.hour(14)                      an hour alone, in a row of them: 14, 2 PM
//   Region.date(d, "dddd, d MMMM yyyy")  the pattern is written day first; the region turns it round where it has to
//   Region.month(d)                      December, by itself
//   Region.week()                        [{day: 1, letter: "M", weekend: false}, ...] from the region's first day on
//   Region.temp(21.4)                    21, or 71 where they count in Fahrenheit (without the degree sign)
// A change of region reaches a program when it starts, as KDE's own does. Whether hours go to 12 or 24 can be somebody's own choice:
//   Region.follow(prefs)                 prefs.hours is "12", "24" or the region's, read as it is each time (Atom's Prefs)

var _home = null, _names = null, _who = null
function follow(who) { _who = who }

function home() {
    if (!_home) _home = Qt.locale()
    return _home
}
function names() {
    if (!_names) {
        const speaks = String((home().uiLanguages || [])[0] || "").replace(/-/g, "_")
        _names = speaks && speaks !== "C" ? Qt.locale(speaks) : home()      // (never the region's own: its names may be in another language)
    }
    return _names
}
// (tests: another region and language)
function pretend(region, language) {
    _home = region ? Qt.locale(region) : null
    _names = language ? Qt.locale(language) : null
}

function _plain(format) { return String(format).replace(/'[^']*'/g, "") }

// ---- the time
function _theirs() { return /a/i.test(_plain(home().timeFormat(1))) }        // (1: Locale.ShortFormat; AM and PM)
function halves(as) {
    const want = as || (_who ? _who.hours : "")
    return want === "12" || want !== "24" && _theirs()
}
function _own(d) { return hours(d) + ":" + minutes(d) }         // (not as the region counts)
function time(d, secs) {
    if (halves() !== _theirs()) return _own(d) + (secs ? ":" + seconds(d) : "") + (halves() ? d.getHours() < 12 ? " AM" : " PM" : "")
    let as = home().timeFormat(1)
    if (secs) as = as.replace(/([:.]?)mm?/, (m, by) => m + (by || ":") + "ss")         // (parted as the minutes are)
    return home().toString(d, as).replace(/[\u202f\u00a0]/g, " ")
}
function clock(d) {     // (a format without its AM/PM would count to 24: the word itself is taken out)
    if (halves() !== _theirs()) return _own(d)
    const t = time(d), word = d.getHours() < 12 ? home().amText : home().pmText
    return !halves() ? t : t.replace(new RegExp(word.replace(/[.\s\u202f\u00a0]/g, "\\W?"), "i"), "").trim()
}
function hours(d, two, as) {        // (`as`: "12" or "24", where whoever shows it says so itself)
    const half = halves(as), n = d.getHours(), h = String(half ? n % 12 || 12 : n)
    return h.length < 2 && (two || !half) ? "0" + h : h
}
function seconds(d) { return String(d.getSeconds()).padStart(2, "0") }
function minutes(d) { return String(d.getMinutes()).padStart(2, "0") }
function hour(h) {
    const n = Number(h)
    return halves() ? (n % 12 || 12) + (n % 24 < 12 ? " AM" : " PM") : String(n).padStart(2, "0")
}

// ---- the date
function dayFirst() {
    const f = _plain(home().dateFormat(0)).replace(/d{3,4}/g, "")            // (0: Locale.LongFormat)
    return f.indexOf("d") >= 0 && f.indexOf("d") < f.indexOf("M")
}
// what stands between the day and the month's full name in the language: " ", " de "
function _between() {
    const m = /(?:^|[^d])d{1,2}((?:[^dMy']|'[^']*')*)MMMM/.exec(String(names().dateFormat(0)))
    return m ? m[1] : " "
}
function _start(s) { return s.charAt(0).toUpperCase() + s.slice(1) }
function date(d, pattern) {
    let p = pattern
    if (!dayFirst()) p = p.replace(/\bd (MMMM?) yyyy/, "$1 d, yyyy").replace(/\bd (MMMM?)/, "$1 d")
    else {
        const by = _between()
        p = p.replace(/\bd MMMM( yyyy)?/, (all, year) => "d" + by + "MMMM" + (year ? (by === " " || by === ". " ? " " : by) + "yyyy" : ""))
    }
    const s = names().toString(d, p)
    return _start(/(^|[^M])MMM([^M]|$)|(^|[^d])ddd([^d]|$)/.test(pattern) ? s.replace(/\./g, "") : s)      // (short names have a full stop in some languages)
}
function month(d) { return _start(names().standaloneMonthName(d.getMonth(), 0)) }

// ---- the week
function firstDay() { return home().firstDayOfWeek % 7 }                     // (0: Sunday)
function week(from) {                 // (`from`: the day it starts on, for who wants another than the region's)
    const works = home().weekDays || [], out = [], first = from === undefined ? firstDay() : from
    for (let i = 0; i < 7; i++) {
        const day = (first + i) % 7
        out.push({ day: day, letter: names().standaloneDayName(day, 2).toUpperCase(), name: names().standaloneDayName(day, 0),       // (2: Locale.NarrowFormat)
                   weekend: works.length ? works.map(w => w % 7).indexOf(day) < 0 : day === 0 || day === 6 })
    }
    return out
}

// ---- the weather
function fahrenheit() { return home().measurementSystem === 1 }              // (1: Locale.ImperialUSSystem)
function temp(c) { return Math.round(fahrenheit() ? c * 9 / 5 + 32 : c) }
