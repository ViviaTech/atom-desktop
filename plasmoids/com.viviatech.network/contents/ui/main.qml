import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.ksysguard.sensors as Sensors
import org.kde.plasma.networkmanagement as PlasmaNM
import Atom
import Rice

// The network as a ring on the bar, beside the other meters: how fast something comes in or goes out, whichever is more
// (on a scale where each step is ten times the last, from 2 kB/s to a full gigabit). Its panel: both speeds, their last
// three minutes and how much went through since the computer started. The speeds are ksystemstats' (every real network
// device together).
PlasmoidItem {
    id: root

    readonly property string myScreenName: root.Window.window ? Screen.name : ""
    PortalHost { id: portal; widget: root; kind: "network"; screenName: root.myScreenName; popup: root.popup }
    readonly property bool panelOpen: portal.open

    RicePalette { id: pal; output: Screen.name }
    readonly property BarContext ctx: fit.context
    readonly property real ui: pal.uiScale * ctx.grow

    // a bar whose islands are on another screen (kwin/rice_islands) samples slowly
    readonly property bool sampling: Shell.barShown(myScreenName)
    readonly property int rate: panelOpen ? 1000 : sampling ? 2500 : 10000
    Sensors.Sensor { id: down; sensorId: "network/all/download"; updateRateLimit: root.rate }
    Sensors.Sensor { id: up; sensorId: "network/all/upload"; updateRateLimit: root.rate }
    Sensors.Sensor { id: downAll; sensorId: "network/all/totalDownload"; updateRateLimit: 10000; enabled: root.panelOpen }
    Sensors.Sensor { id: upAll; sensorId: "network/all/totalUpload"; updateRateLimit: 10000; enabled: root.panelOpen }
    PlasmaNM.NetworkStatus { id: netStatus }
    function num(s) { const v = Number(s.value); return isFinite(v) && v > 0 ? v : 0 }
    PlasmaNM.WirelessStatus { id: wifi }
    // the Wi-Fi network by its own name (never cut out of Plasma's sentence: that only worked in English), else a cable
    readonly property string netName: String(wifi.wifiSSID || "") || (String(netStatus.activeConnections || "").trim() !== "" ? "Wired" : "")

    function level(v) { return v <= 2000 ? 0 : Math.min(100, 100 * Math.log(v / 2000) / Math.log(125e6 / 2000)) }
    function size(v) {
        const units = ["B", "kB", "MB", "GB", "TB"]
        let i = 0
        while (v >= 1000 && i < units.length - 1) { v /= 1000; i++ }
        return (i < 1 || v >= 100 ? Math.round(v) : v.toFixed(1)) + " " + units[i]
    }

    // three minutes of both, a sample every 2 s on the bar that shows its islands; the next one goes on from there
    readonly property int samples: 90
    property var history: [[], []]
    onSamplingChanged: if (sampling && Shell.meters.network) history = Shell.meters.network
    Timer {
        interval: 2000; running: root.sampling; repeat: true; triggeredOnStart: true
        onTriggered: {
            root.history = [root.num(down), root.num(up)].map((v, i) => root.history[i].concat([v]).slice(-root.samples))
            Shell.meters.network = root.history
        }
    }
    readonly property real peak: Math.max(100e3, ...history[0], ...history[1])

    BarFit { id: fit; widget: root }
    readonly property real barLength: (ctx.padStart + ring + ctx.padEnd) * ui      // (along the bar)
    readonly property real ring: ctx.upright ? 26 : 22
    readonly property var riceFit: [barLength]
    toolTipMainText: root.netName || "Network"
    toolTipSubText: "Down " + size(num(down)) + "/s  ·  up " + size(num(up)) + "/s"
    preferredRepresentation: compactRepresentation

    compactRepresentation: MouseArea {
        hoverEnabled: true
        // (whole pixels, as every widget of the bar)
        Layout.minimumWidth: root.ctx.upright ? 0 : Math.ceil(root.barLength)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: root.ctx.upright ? Math.ceil(root.barLength) : 0
        Layout.preferredHeight: Layout.minimumHeight
        Layout.fillHeight: !root.ctx.upright
        Layout.fillWidth: root.ctx.upright
        onClicked: portal.toggle()
        onContainsMouseChanged: if (containsMouse) portal.hover(); else portal.unhover()
        RingGlyph {
            readonly property real off: (root.ctx.padStart - root.ctx.padEnd) * root.ui / 2
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: root.ctx.upright ? 0 : off
            anchors.verticalCenterOffset: root.ctx.upright ? off : 0
            ui: root.ui * root.ring / 22
            value: root.level(Math.max(root.num(down), root.num(up)))
            icon: "swap_vert"
            from: pal.primary
            to: pal.primary
            ink: pal.fg
        }
    }

    property Component popup: Component {
        Item {
            implicitWidth: 380
            implicitHeight: content.implicitHeight + 2 * Tokens.space.lg
            PopupIn {
                anchors.fill: parent
                active: root.panelOpen
                ricePalette: pal
                ColumnLayout {
                    id: content
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.lg }
                    spacing: Tokens.space.lg
                    PopupHeader {
                        Layout.fillWidth: true
                        palette: pal
                        title: "Network"
                        subtitle: root.netName || "Not connected"
                        trailing: IconButton {
                            palette: pal
                            icon: "settings"
                            tooltip: "Network settings"
                            size: 34
                            onClicked: { portal.close(); sh.exec("network", [sh.home + "/.config/plasma-rice/bin/systemsettings", "kcm_networkmanagement"]) }
                        }
                    }
                    GlassCard {
                        Layout.fillWidth: true
                        implicitHeight: col.implicitHeight + 2 * Tokens.space.md
                        palette: pal
                        ColumnLayout {
                            id: col
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.md }
                            spacing: Tokens.space.md
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Tokens.space.md
                                Repeater {
                                    model: [{ icon: "arrow_downward", label: "down", tint: "primary" }, { icon: "arrow_upward", label: "up", tint: "tertiary" }]
                                    RowLayout {
                                        id: way
                                        required property var modelData
                                        required property int index
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        spacing: Tokens.space.sm
                                        Text {
                                            text: way.modelData.icon
                                            color: pal[way.modelData.tint]
                                            font.family: Tokens.font.icons
                                            font.pixelSize: 20
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 0
                                            Text {
                                                Layout.fillWidth: true
                                                text: root.size(root.num(way.index ? up : down)) + "/s"
                                                Accessible.name: text + " " + way.modelData.label
                                                color: pal.fg
                                                font.family: Tokens.font.ui
                                                font.weight: Font.Bold
                                                font.pixelSize: Tokens.size.title
                                                font.features: { "tnum": 1 }
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                text: root.size(root.num(way.index ? upAll : downAll)) + " " + way.modelData.label + " since startup"
                                                elide: Text.ElideRight
                                                color: pal.muted
                                                font.family: Tokens.font.ui
                                                font.pixelSize: Tokens.size.caption
                                                font.features: { "tnum": 1 }
                                            }
                                        }
                                    }
                                }
                            }
                            HistoryGraph {
                                Layout.fillWidth: true
                                samples: root.samples
                                ink: pal.fg
                                ceiling: root.peak * 1.08
                                lines: [{ points: root.history[0], a: pal.primary, b: pal.primary }, { points: root.history[1], a: pal.tertiary, b: pal.tertiary }]
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Text { Layout.fillWidth: true; text: "last 3 minutes"; color: pal.muted; font.family: Tokens.font.ui; font.pixelSize: Tokens.size.caption }
                                Text { text: "peak " + root.size(Math.max(0, ...root.history[0], ...root.history[1])) + "/s"; color: pal.muted; font.family: Tokens.font.ui; font.pixelSize: Tokens.size.caption; font.features: { "tnum": 1 } }
                            }
                        }
                    }
                }
            }
        }
    }
    RiceShell { id: sh }
    // never shown (the popup is the shell's), but a panel applet draws nothing without one
    fullRepresentation: Item {}
}
