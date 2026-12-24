// Atom › Weather & calendar: the city the desk's weather is for, the person's own calendars (atom/calendars.py), and
// whose public holidays the calendar shows. City and country follow the system until something is typed here. What's
// typed is looked up first: a city that isn't found, or an address with no calendar behind it, isn't kept.
// Edits stage into AtomBackend.dirty and commit via the footer's explicit Apply pill.
import QtQuick
import QtQuick.Layouts
import AtomSkin 1.0
import AtomSettingsBackend 1.0
import "controls"

Item {
    id: placePage

    required property var nav

    readonly property var place: AtomBackend.place || ({})
    readonly property string cityState: place.cityState || ""
    readonly property string regionUnknown: place.regionUnknown || ""

    readonly property string cityWords: {
        const about = place.cityText || ""
        switch (cityState) {
        case "looking": return "Looking for " + about + "…"
        case "found": return "Found: " + about + "."
        case "unknown": return "There's no place called “" + about + "”, so this isn't kept. Check the spelling, or take a bigger town nearby."
        case "offline": return "It can't be looked up right now, so the weather comes once there's a connection."
        }
        if (place.city)
            return "The wrong one of several? Add its country or state: Portland, Maine."
        return place.systemCity ? "Left empty, it's the city of your time zone."
                                : "Your time zone names no city, so there's no weather until you type yours."
    }
    readonly property string regionWords: regionUnknown
        ? "There's no country or region called “" + regionUnknown + "” here, so this isn't kept. Try its English name."
        : "Left empty, it's the country your system is set to. Regions with days of their own work too: Bavaria, Scotland."

    readonly property var look: AtomBackend.calendarLook || ({})
    readonly property string lookWords: look.looking ? "Looking at it…"
        : look.error || "Paste the address it has for other apps. In Google Calendar: Settings, the calendar's name, “Secret address in iCal format”. "
          + "Outlook, iCloud, Proton and Nextcloud have one too. Atom only reads it."
    function calendarWords(c) {
        const n = Number(c.events || 0), ahead = n === 1 ? "1 event coming up" : n ? n + " events coming up" : "nothing coming up"
        const from = c.name === c.server ? "" : c.server + "  ·  "
        if (c.gone) return "It goes when you apply."
        if (c.fresh) return from + ahead + ". Apply to connect it."
        if (!c.ok) return c.error + " Until then you see what it had."
        return "Connected  ·  " + from + ahead
    }

    implicitWidth: 1000
    implicitHeight: pageCol.implicitHeight

    component Heading: Text {
        color: Skin.ink ?? "#e6e8f0"
        font.family: Skin.wideFont || "Hubot Sans"
        font.pixelSize: 24
        font.weight: Font.DemiBold
        font.variableAxes: ({ "wdth": 108, "wght": 600 })
    }

    ColumnLayout {
        id: pageCol
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 0

        Item {
            id: secWeather
            Layout.fillWidth: true
            Layout.topMargin: 34
            implicitHeight: weatherCol.implicitHeight

            ColumnLayout {
                id: weatherCol
                anchors { left: parent.left; right: parent.right; top: parent.top }
                spacing: 18

                Heading { text: "Weather" }

                AtomOptionRow {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 1000
                    nav: placePage.nav
                    fkey: "place:city"
                    option: ({ type: "text", label: "City", desc: placePage.cityWords, placeholder: placePage.place.systemCity || "Your city" })
                    value: placePage.place.cityField || ""
                    sectionItem: secWeather
                    onPicked: next => AtomBackend.setCity(next)
                }
            }
        }

        Item {
            id: secCalendars
            Layout.fillWidth: true
            Layout.topMargin: 34
            implicitHeight: calendarsCol.implicitHeight

            ColumnLayout {
                id: calendarsCol
                anchors { left: parent.left; right: parent.right; top: parent.top }
                spacing: 10

                Heading {
                    Layout.bottomMargin: 8
                    text: "Your calendars"
                }

                Repeater {
                    model: AtomBackend.calendars.length
                    delegate: AtomListRow {
                        id: mine
                        required property int index
                        readonly property var cal: AtomBackend.calendars[index] || ({})
                        Layout.fillWidth: true
                        Layout.maximumWidth: 1000
                        nav: placePage.nav
                        quiet: true
                        glyph: cal.gone ? "event_busy" : cal.fresh || cal.ok ? "event_available" : "cloud_off"
                        title: String(cal.name || "")
                        subtitle: placePage.calendarWords(cal)
                        sectionItem: secCalendars

                        AtomPill {
                            anchors.verticalCenter: parent.verticalCenter
                            nav: placePage.nav
                            fkey: "place:calendar:" + mine.cal.id
                            small: true
                            text: mine.cal.gone ? "Keep it" : "Remove"
                            tip: text + ": " + mine.title
                            help: mine.cal.gone ? "It stays connected." : "Its events leave Atom's calendar. The calendar itself isn't touched."
                            takes: mine.cal.gone ? "" : "removes"
                            sectionItem: secCalendars
                            onTriggered: AtomBackend.removeCalendar(mine.cal.id, !mine.cal.gone)
                        }
                    }
                }

                AtomOptionRow {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 1000
                    nav: placePage.nav
                    fkey: "place:connect"
                    option: ({ type: "text", label: AtomBackend.calendars.length ? "Connect another" : "Connect a calendar",
                               desc: placePage.lookWords, placeholder: "https://…  .ics", limit: 2000, retries: true })
                    value: placePage.look.text || ""
                    sectionItem: secCalendars
                    onPicked: next => AtomBackend.connectCalendar(next)
                }
            }
        }

        Item {
            id: secHolidays
            Layout.fillWidth: true
            Layout.topMargin: 34
            implicitHeight: holidaysCol.implicitHeight

            ColumnLayout {
                id: holidaysCol
                anchors { left: parent.left; right: parent.right; top: parent.top }
                spacing: 10

                Heading {
                    Layout.bottomMargin: 8
                    text: "Holidays"
                }

                AtomOptionRow {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 1000
                    nav: placePage.nav
                    fkey: "place:holidays"
                    option: ({ type: "bool", label: "Public holidays in the calendar", desc: "They come with Atom: no account, no connection." })
                    value: placePage.place.showHolidays !== false
                    sectionItem: secHolidays
                    onPicked: next => AtomBackend.setHolidays(next ? "" : "none")
                }

                AtomOptionRow {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 1000
                    visible: placePage.place.showHolidays !== false
                    nav: placePage.nav
                    fkey: "place:region"
                    option: ({ type: "text", label: "Country or region", desc: placePage.regionWords, placeholder: placePage.place.systemRegion || "Your country" })
                    value: placePage.place.regionField || ""
                    sectionItem: secHolidays
                    onPicked: next => AtomBackend.setHolidays(next)
                }
            }
        }
    }
}
