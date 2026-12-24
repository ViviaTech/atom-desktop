.pragma library
// Dates, times and temperatures as this region writes them (Settings > Region & Language: Qt's locale), with the names of
// days and months in the language the desktop speaks (they stand among Atom's own words: an English desktop in Portugal
// says "Thursday 24 December", not "quinta-feira").
//
//   Region.time(d)                       14:05, 2:05 PM
//   Region.clock(d)                      the same without AM/PM, where there's no room for it (14:05, 2:05)
//   Region.hours(d), minutes(d)          the two halves of a big clock; hours(d, true): always two digits
//   Region.hour(14)                      an hour alone, in a row of them: 14, 2 PM
//   Region.date(d, "dddd, d MMMM yyyy")  the pattern is written day first; the region turns it round where it has to
//   Region.month(d)                      December, by itself
//   Region.week()                        [{day: 1, letter: "M", weekend: false}, ...] from the region's first day on
//   Region.temp(21.4)                    21, or 71 where they count in Fahrenheit (without the degree sign)
// A change of region reaches a program when it starts, as KDE's own does.

var _home = null, _names = null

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
function halves() { return /a/i.test(_plain(home().timeFormat(1))) }        // (1: Locale.ShortFormat; AM and PM)
function time(d) { return home().toString(d, home().timeFormat(1)).replace(/[\u202f\u00a0]/g, " ") }
function clock(d) {     // (a format without its AM/PM would count to 24: the word itself is taken out)
    const t = time(d), word = d.getHours() < 12 ? home().amText : home().pmText
    return !halves() ? t : t.replace(new RegExp(word.replace(/[.\s\u202f\u00a0]/g, "\\W?"), "i"), "").trim()
}
function _h(h) { return halves() ? h % 12 || 12 : h }
function hours(d, two) {
    const h = String(_h(d.getHours()))
    return h.length < 2 && (two || !halves()) ? "0" + h : h
}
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
function week() {
    const works = home().weekDays || [], out = []
    for (let i = 0; i < 7; i++) {
        const day = (firstDay() + i) % 7
        out.push({ day: day, letter: names().standaloneDayName(day, 2).toUpperCase(), name: names().standaloneDayName(day, 0),       // (2: Locale.NarrowFormat)
                   weekend: works.length ? works.map(w => w % 7).indexOf(day) < 0 : day === 0 || day === 6 })
    }
    return out
}

// ---- the weather
function fahrenheit() { return home().measurementSystem === 1 }              // (1: Locale.ImperialUSSystem)
function temp(c) { return Math.round(fahrenheit() ? c * 9 / 5 + 32 : c) }
