import QtQuick
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.private.volume as Vol
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.bluezqt as BluezQt
import org.kde.notificationmanager as NM
import Rice

// The system's state in glyphs, one place to click on the bar (network, Bluetooth, sound, a microphone in use, the
// battery, Do Not Disturb): it opens the control center, or, with `kind: "quick"`, its light version. The status
// island (com.viviatech.status) and Quick settings (com.viviatech.quick) both wear it.
Island {
    id: sys
    required property RicePalette ricePalette
    property real ui: 1
    kind: "control"
    function u(n) { return Math.round(n * ui) }
    implicitWidth: glyphRow.implicitWidth + u(12)

    PlasmaNM.ConnectionIcon { id: net }
    readonly property string netGlyph: {
        const n = String(net.connectionIcon || "")
        if (n.indexOf("wired") >= 0) return "lan"
        if (n.indexOf("offline") >= 0 || n.indexOf("disconnected") >= 0 || n === "") return "signal_disconnected"
        if (n.indexOf("excellent") >= 0 || n.indexOf("100") >= 0) return "wifi"
        if (n.indexOf("good") >= 0 || n.indexOf("75") >= 0) return "network_wifi_3_bar"
        if (n.indexOf("ok") >= 0 || n.indexOf("50") >= 0) return "network_wifi_2_bar"
        if (n.indexOf("weak") >= 0 || n.indexOf("25") >= 0 || n.indexOf("none") >= 0 || n.indexOf("00") >= 0) return "network_wifi_1_bar"
        if (n.indexOf("wireless") >= 0) return "wifi"
        return "lan"
    }
    readonly property var bt: BluezQt.Manager
    readonly property bool btConnected: Array.prototype.slice.call(bt.devices || []).some(d => d.connected)
    readonly property var sink: Vol.PreferredDevice.sink
    Vol.SourceOutputModel { id: recording }
    P5Support.DataSource { engine: "powermanagement"; connectedSources: ["Battery"]; onNewData: (s, d) => sys.batt = d }
    property var batt: ({})
    readonly property bool hasBattery: batt["Has Battery"] === true
    readonly property int charge: Number(batt["Percent"]) || 0
    readonly property bool charging: batt["State"] === "Charging" || batt["State"] === "FullyCharged"
    NM.Settings { id: notifySettings }
    readonly property bool dnd: { const t = notifySettings.notificationsInhibitedUntil; return !!t && !isNaN(t) && t > new Date() }

    // the glyphs, left to right
    readonly property var glyphs: {
        const g = []
        if (dnd) g.push({ g: "do_not_disturb_on", c: ricePalette.tertiary })
        if (recording.count > 0) g.push({ g: "mic", c: ricePalette.warn })
        g.push({ g: netGlyph, c: ricePalette.fg })
        if (bt.bluetoothOperational && btConnected) g.push({ g: "bluetooth_connected", c: ricePalette.fg })
        g.push({ g: !sink || sink.muted ? "volume_off" : sink.volume > 65536 * 0.6 ? "volume_up" : sink.volume > 0 ? "volume_down" : "volume_mute", c: !sink || sink.muted ? ricePalette.muted : ricePalette.fg })
        if (hasBattery) g.push({ g: charging ? "battery_charging_full" : charge <= 10 ? "battery_alert" : "battery_" + Math.min(6, Math.round(charge / 100 * 6)) + "_bar",
                                 c: !charging && charge <= 15 ? ricePalette.bad : ricePalette.fg })
        return g
    }

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: sys.u(5)
        anchors.bottomMargin: sys.u(5)
        radius: height / 2
        color: C.alpha(sys.open ? sys.ricePalette.primary : sys.ricePalette.fg, sys.open ? 0.22 : sys.containsMouse ? 0.08 : 0)
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
    }
    Row {
        id: glyphRow
        anchors.centerIn: parent
        spacing: sys.u(7)
        Repeater {
            model: sys.glyphs
            Text {
                required property var modelData
                anchors.verticalCenter: parent.verticalCenter
                text: modelData.g
                color: sys.open ? sys.ricePalette.primary : modelData.c
                font.family: Tokens.font.icons
                font.pixelSize: sys.u(22)
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
        }
    }
}
