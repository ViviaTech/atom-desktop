import QtQuick
import QtTest
import "../../qml/Rice/Region.js" as Region

// Dates, times and temperatures the region's way, in the desktop's language (qml/Rice/Region.js).
TestCase {
    name: "Region"
    readonly property date at: new Date(2026, 11, 24, 14, 5)
    readonly property date early: new Date(2026, 2, 1, 0, 7)
    function cleanup() { Region.pretend("", ""); Region.follow(null) }

    function test_hours_somebody_chose() {
        Region.pretend("en_GB", "en_GB"); Region.follow(chosen)
        chosen.hours = "12"
        shown.at = early; shown.at = at             // (a clock's next minute: from then on it knows whose choice it follows)
        compare(Region.time(at), "2:05 PM"); compare(Region.clock(at), "2:05"); compare(Region.time(early), "12:07 AM"); compare(Region.hour(14), "2 PM")
        compare(shown.text, "2:05 PM")
        chosen.hours = "24"
        Region.pretend("en_US", "en_US")
        compare(Region.time(at), "14:05"); compare(Region.clock(early), "00:07"); compare(Region.hour("9"), "09")
        compare(shown.text, "14:05")                // (what shows a time follows)
        chosen.hours = "region"
        compare(shown.text, "2:05 PM")
        compare(Region.hours(at, true, "24"), "14"); compare(Region.hours(at, true, "12"), "02")
    }
    QtObject { id: chosen; property string hours: "" }
    Text { id: shown; property date at: new Date(2026, 0, 1); text: Region.time(at) }

    function test_a_region_of_day_first_and_24_hours() {
        Region.pretend("en_GB", "en_GB")
        compare(Region.time(at), "14:05")
        compare(Region.clock(at), "14:05")
        compare(Region.hours(early), "00"); compare(Region.minutes(early), "07")
        compare(Region.hour("09"), "09")
        compare(Region.date(at, "dddd, d MMMM yyyy"), "Thursday, 24 December 2026")
        compare(Region.date(at, "ddd d"), "Thu 24")
        compare(Region.date(at, "d MMM"), "24 Dec")
        compare(Region.month(at), "December")
        compare(Region.week().map(w => w.letter).join(""), "MTWTFSS")
        compare(Region.week().map(w => w.weekend), [false, false, false, false, false, true, true])
        compare(Region.temp(21.4), 21)
    }
    function test_the_united_states() {
        Region.pretend("en_US", "en_US")
        compare(Region.time(at), "2:05 PM")
        compare(Region.clock(at), "2:05")
        compare(Region.time(early), "12:07 AM")
        compare(Region.hours(at), "2"); compare(Region.hours(at, true), "02"); compare(Region.hours(early), "12")
        compare(Region.hour("14"), "2 PM"); compare(Region.hour(0), "12 AM"); compare(Region.hour(12), "12 PM")
        compare(Region.date(at, "dddd, d MMMM yyyy"), "Thursday, December 24, 2026")
        compare(Region.date(at, "dddd  ·  d MMMM"), "Thursday  ·  December 24")
        compare(Region.date(at, "ddd d"), "Thu 24")
        compare(Region.date(at, "d MMM"), "Dec 24")
        compare(Region.week().map(w => w.letter).join(""), "SMTWTFS")
        compare(Region.week()[0].weekend, true); compare(Region.week()[1].weekend, false)
        compare(Region.temp(21.4), 71); compare(Region.temp(-40), -40)
    }
    function test_portuguese() {
        Region.pretend("pt_PT", "pt_PT")
        compare(Region.time(at), "14:05")
        compare(Region.date(at, "dddd, d MMMM yyyy"), "Quinta-feira, 24 de dezembro de 2026")
        compare(Region.date(at, "d MMMM"), "24 de dezembro")
        verify(Region.date(at, "ddd d MMM").indexOf(".") < 0, Region.date(at, "ddd d MMM"))
        compare(Region.month(at), "Dezembro")
        compare(Region.week().length, 7)
    }
    function test_an_english_desktop_in_portugal() {
        Region.pretend("pt_PT", "en_US")
        compare(Region.time(at), "14:05")
        compare(Region.date(at, "dddd, d MMMM yyyy"), "Thursday, 24 December 2026")
        compare(Region.date(at, "d MMMM"), "24 December")
        compare(Region.month(at), "December")
        compare(Region.temp(21.4), 21)
    }
    function test_a_german_day_keeps_its_full_stop() {
        Region.pretend("de_DE", "de_DE")
        compare(Region.date(at, "dddd, d MMMM yyyy"), "Donnerstag, 24. Dezember 2026")
        compare(Region.week()[0].letter, "M")
    }
    function test_the_seconds_too() {
        const now = new Date(2026, 0, 1, 14, 5, 9)
        for (const [region, said] of [["pt_PT", "14:05:09"], ["en_US", "2:05:09 PM"], ["fi_FI", "14.05.09"], ["ko_KR", "2:05:09"]]) {
            Region.pretend(region, "")
            verify(Region.time(now, true).indexOf(said) >= 0, region + ": " + Region.time(now, true))
        }
        for (const l of Qt.locale().uiLanguages.concat(["fr_CA", "bg_BG", "ar_EG", "da_DK"])) { Region.pretend(l.replace("-", "_"), ""); verify(Region.time(now, true).length > Region.time(now).length, l) }
        Region.pretend("", "")
    }
    function test_a_week_from_another_day() {
        Region.pretend("de_DE", "en_US")
        compare(Region.week(0).map(d => d.day), [0, 1, 2, 3, 4, 5, 6])
        compare(Region.week(6)[0].name, "Saturday")
        compare(Region.week(0).filter(d => d.weekend).map(d => d.day), [0, 6])
        compare(Region.week()[0].day, 1)
    }
    function test_nothing_breaks_anywhere() {
        for (const l of ["fr_FR", "es_ES", "it_IT", "nl_NL", "pl_PL", "cs_CZ", "fi_FI", "da_DK", "sv_SE", "tr_TR", "ru_RU", "ja_JP", "zh_CN", "ko_KR", "ar_EG", "he_IL", "hu_HU", "pt_BR", "C"]) {
            Region.pretend(l, l)
            for (const s of [Region.time(at), Region.clock(at), Region.hours(at), Region.minutes(at), Region.hour(14), Region.month(at),
                             Region.date(at, "dddd, d MMMM yyyy"), Region.date(at, "ddd d"), Region.date(at, "d MMM"), Region.date(at, "dddd d MMMM")])
                verify(s.length > 0 && s.indexOf("undefined") < 0 && s.indexOf("MMM") < 0, l + ": " + s)
            compare(Region.week().length, 7)
            compare(Region.week()[0].day, Region.firstDay())
        }
    }
    function test_this_pc() {
        verify(Region.time(at).length >= 4)
        verify(Region.names().name.length > 0)
    }
}
