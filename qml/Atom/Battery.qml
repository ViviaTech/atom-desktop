pragma Singleton
import QtQuick
import org.kde.plasma.plasma5support as P5Support

// The computer's battery, for whatever shows it (`here`: it has one).
QtObject {
    id: bat
    readonly property bool here: cell["Has Battery"] === true
    readonly property int charge: Number(cell["Percent"]) || 0                                  // of a hundred
    readonly property bool charging: cell["State"] === "Charging" || cell["State"] === "FullyCharged"
    readonly property bool unplugged: here && mains["Plugged in"] === false
    readonly property int minutes: Math.round((Number(cell["Smoothed Remaining msec"]) || 0) / 60000)       // how long it still lasts (0: not known)
    // its glyph; `low`: from there down it's nearly empty
    function glyph(low) { return charging ? "battery_charging_full" : charge <= low ? "battery_alert" : "battery_" + Math.min(6, Math.round(charge / 100 * 6)) + "_bar" }

    property var cell: ({})
    property var mains: ({})
    property P5Support.DataSource source: P5Support.DataSource {
        engine: "powermanagement"
        connectedSources: ["Battery", "AC Adapter"]
        onNewData: (name, data) => { if (name === "Battery") bat.cell = data; else bat.mains = data }
    }
}
