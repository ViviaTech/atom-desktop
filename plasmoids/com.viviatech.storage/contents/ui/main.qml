import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import Atom
import Rice
import "disks.js" as Disks

// The disks as a ring on the bar, beside the other meters: how full the fullest is (warm past 85 %, red past 95 %). Its
// panel lists every one with what's left on it; a click opens it in your file manager. Read with df: when the bar's
// islands come here, every five minutes and as the panel opens.
PlasmoidItem {
    id: root

    readonly property string myScreenName: root.Window.window ? Screen.name : ""
    PortalHost { id: portal; widget: root; kind: "storage"; screenName: root.myScreenName; popup: root.popup }
    readonly property bool panelOpen: portal.open

    RicePalette { id: pal; output: Screen.name }
    readonly property BarContext ctx: fit.context
    readonly property real ui: pal.uiScale * ctx.grow

    property var disks: []
    readonly property var worst: Disks.fullest(disks)
    function heat(v, base) { return v >= 95 ? pal.bad : v >= 85 ? pal.warn : pal[base] }

    RiceShell {
        id: sh
        onNewData: (source, data) => {
            if (source.indexOf("#disks") < 0) return
            const l = Disks.parse(data["stdout"])
            if (l.length) root.disks = l
        }
    }
    // (local ones only, and a limit: a disk that stopped answering would keep df waiting)
    function read() { sh.connectSource("LC_ALL=C timeout 10 df -lB1 --output=source,fstype,size,used,avail,target 2>/dev/null #disks") }
    onPanelOpenChanged: if (panelOpen) read()
    Timer { interval: 300000; running: Shell.barShown(root.myScreenName); repeat: true; triggeredOnStart: true; onTriggered: root.read() }

    BarFit { id: fit; widget: root }
    readonly property real barLength: (ctx.padStart + ring + ctx.padEnd) * ui      // (along the bar)
    readonly property real ring: ctx.upright ? 26 : 22
    readonly property var riceFit: [barLength]
    toolTipMainText: "Storage"
    toolTipSubText: disks.map(d => d.name + ": " + Disks.size(d.avail) + " free").join("\n")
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
            value: root.worst ? root.worst.percent : 0
            icon: "hard_drive"
            from: root.heat(value, "primary")
            to: root.heat(value, "primary")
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
                    spacing: Tokens.space.sm
                    PopupHeader {
                        Layout.fillWidth: true
                        Layout.bottomMargin: Tokens.space.sm
                        palette: pal
                        title: "Storage"
                        subtitle: root.disks.length ? Disks.size(root.disks.reduce((a, d) => a + d.avail, 0)) + " free"
                                                      + (root.disks.length > 1 ? " on " + root.disks.length + " disks" : "") : "Looking at your disks…"
                    }
                    Repeater {
                        model: root.disks
                        GlassCard {
                            id: card
                            required property var modelData
                            function open() {
                                portal.close()
                                if (Shell.debug) console.warn("ATOM storage open", modelData.path)
                                else sh.exec("storage", ["xdg-open", modelData.path])
                            }
                            Accessible.role: Accessible.Button
                            Accessible.name: "Open " + (modelData.name || modelData.path)
                            Accessible.description: Disks.size(modelData.used) + " of " + Disks.size(modelData.size) + " used"
                            Accessible.onPressAction: open()
                            Layout.fillWidth: true
                            implicitHeight: col.implicitHeight + 2 * Tokens.space.md
                            palette: pal
                            Rectangle {
                                anchors.fill: parent
                                radius: card.radius
                                color: C.alpha(pal.fg, area.pressed ? 0.08 : area.containsMouse ? 0.05 : 0)
                                Behavior on color { ColorAnimation { duration: Tokens.fast } }
                            }
                            ColumnLayout {
                                id: col
                                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Tokens.space.md }
                                spacing: Tokens.space.sm
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Tokens.space.sm
                                    Text { text: card.modelData.name; color: pal.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: Tokens.size.body }
                                    Text { Layout.fillWidth: true; text: card.modelData.path; elide: Text.ElideMiddle; color: pal.muted; font.family: Tokens.font.ui; font.pixelSize: Tokens.size.caption }
                                    Text {
                                        text: Disks.size(card.modelData.avail) + " free"
                                        color: root.heat(card.modelData.percent, "fg")
                                        font.family: Tokens.font.ui
                                        font.weight: Font.Bold
                                        font.pixelSize: Tokens.size.label
                                        font.features: { "tnum": 1 }
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    implicitHeight: 6
                                    radius: 3
                                    color: C.alpha(pal.fg, 0.08)
                                    Rectangle {
                                        height: parent.height
                                        radius: 3
                                        width: Math.max(height, parent.width * Math.min(1, card.modelData.percent / 100))
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0; color: root.heat(card.modelData.percent, "primary") }
                                            GradientStop { position: 1; color: root.heat(card.modelData.percent, "primary") }
                                        }
                                    }
                                }
                                Text {
                                    text: Disks.size(card.modelData.used) + " of " + Disks.size(card.modelData.size) + " used"
                                    color: pal.muted
                                    font.family: Tokens.font.ui
                                    font.pixelSize: Tokens.size.caption
                                    font.features: { "tnum": 1 }
                                }
                            }
                            MouseArea {
                                id: area
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: card.open()
                            }
                        }
                    }
                }
            }
        }
    }
    // never shown (the popup is the shell's), but a panel applet draws nothing without one
    fullRepresentation: Item {}
}
