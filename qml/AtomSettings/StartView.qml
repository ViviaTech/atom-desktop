// What Settings opens on: the eight things most people come for, each with how it is now (Wi-Fi and Bluetooth with their
// switch too), and the pages opened last. The search stands wide over it (TopBar's startMode); KDE's groups stay at the side.
import QtQuick
import QtQuick.Layouts
import AtomSkin 1.0
import AtomSettingsBackend 1.0
import "controls"

Item {
    id: start

    required property var nav

    readonly property var radio: radioLoader.item
    readonly property var wanted: [
        { id: "kcm_networkmanagement", glyph: radio && !radio.wifiHere ? "lan" : "wifi", name: radio && !radio.wifiHere ? "Network" : "Wi-Fi", say: radio ? radio.wifiText : "", radio: "wifi" },
        { id: "kcm_bluetooth", glyph: "bluetooth", name: "Bluetooth", say: radio ? radio.btText : "", radio: "bt" },
        { id: "kcm_kscreen", glyph: "monitor", name: "Display" },
        { id: "kcm_pulseaudio", glyph: "volume_up", name: "Sound" },
        { id: "atom_customize", glyph: "layers", name: "Customize" },
        { id: "kcm_notifications", glyph: "notifications", name: "Notifications" },
        { id: "kcm_powerdevilprofilesconfig", glyph: "bolt", name: "Power" },
        { id: "atom_manager", glyph: "system_update", name: "Updates" },
    ].filter(w => !!Host.pageInfo(w.id).id)         // (one this PC doesn't have isn't offered)
    readonly property var recent: {
        const taken = wanted.map(w => w.id)
        return (Host.recentPages || []).filter(id => taken.indexOf(id) < 0 && !!Host.pageInfo(id).id).slice(0, cols)
    }
    readonly property int cols: width >= 760 ? 4 : 2
    readonly property real cardW: (width - (cols - 1) * 14) / cols

    function value(id) { const v = (Host.values || ({}))[id]; return v !== undefined && v !== null ? String(v) : "" }
    function openPage(id, how) { nav.requestOpenPage(id, { stay: false }) }

    implicitWidth: 960
    implicitHeight: col.implicitHeight + 40

    Loader { id: radioLoader; source: "Radios.qml" }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 6 }
        spacing: 0

        Grid {
            Layout.fillWidth: true
            columns: start.cols
            columnSpacing: 14
            rowSpacing: 14

            Repeater {
                model: start.wanted.map(w => w.id)
                delegate: Item {
                    id: card
                    required property string modelData
                    readonly property var info: start.wanted.find(w => w.id === modelData) || ({})
                    readonly property string say: info.say || start.value(modelData)
                    readonly property bool canSwitch: !!start.radio && (info.radio === "wifi" ? start.radio.wifiHere : info.radio === "bt" ? start.radio.btHere : false)
                    readonly property bool switched: canSwitch && (info.radio === "wifi" ? start.radio.wifiOn : start.radio.btOn)
                    width: start.cardW
                    height: 152

                    Rectangle {
                        anchors.fill: parent
                        radius: 20
                        color: cardMark.hovered ? (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12)) : (Skin.panel ?? Qt.rgba(0.08, 0.08, 0.12, 0.52))
                        border.width: 1
                        border.color: Skin.rim ?? Qt.rgba(1, 1, 1, 0.11)
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }
                    Rectangle {
                        x: 18; y: 18
                        width: 46; height: 46; radius: 23
                        color: Qt.alpha(Skin.primary ?? "#7aa2f7", 0.24)
                        Text {
                            anchors.centerIn: parent
                            text: card.info.glyph || ""
                            color: Skin.ink ?? "#e6e8f0"
                            font.family: Skin.iconFont || "Material Symbols Rounded"
                            font.pixelSize: 25
                            font.variableAxes: ({ "opsz": 24, "wght": 400 })
                        }
                    }
                    Column {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 18; rightMargin: 18; bottomMargin: 17 }
                        spacing: 4
                        Text {
                            width: parent.width
                            text: card.info.name || ""
                            color: Skin.ink ?? "#e6e8f0"
                            font.family: Skin.uiFont || "Inter"
                            font.pixelSize: 19
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: card.say || " "
                            color: Skin.ink2 ?? "#a9b1d6"
                            font.family: Skin.uiFont || "Inter"
                            font.pixelSize: 14
                            elide: Text.ElideRight
                        }
                    }
                    FocusMark {
                        id: cardMark
                        anchors.fill: parent
                        nav: start.nav
                        fkey: "s:" + card.modelData
                        zone: "main"
                        actionKind: "page"
                        tip: card.info.name || ""
                        help: card.say
                        lensRadius: 20
                        onActivated: how => start.openPage(card.modelData, how)

                        // the switch, apart from opening the page (inside the card's mark: Right goes to it first, Left comes back)
                        AtomSwitch {
                            id: sw
                            visible: card.canSwitch
                            anchors { right: parent.right; top: parent.top; rightMargin: 18; topMargin: 28 }
                            checked: card.switched
                        }
                        FocusMark {
                            visible: card.canSwitch
                            focusEnabled: card.canSwitch
                            anchors { fill: sw; margins: -8 }
                            nav: start.nav
                            fkey: "s:sw:" + card.modelData
                            zone: "main"
                            actionKind: "tog"
                            tip: card.info.name || ""
                            help: card.switched ? "On: turn it off here" : "Off: turn it on here"
                            chosen: card.switched
                            lensRadius: 20
                            onActivated: how => card.info.radio === "wifi" ? start.radio.setWifi(!card.switched) : start.radio.setBt(!card.switched)
                        }
                    }
                }
            }
        }

        Text {
            visible: start.recent.length > 0
            Layout.fillWidth: true
            Layout.topMargin: 30
            Layout.bottomMargin: 11
            text: "Opened last"
            color: Skin.ink2 ?? "#a9b1d6"
            font.family: Skin.uiFont || "Inter"
            font.pixelSize: 12
            font.weight: Font.DemiBold
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.15
        }
        Grid {
            visible: start.recent.length > 0
            Layout.fillWidth: true
            columns: start.cols
            columnSpacing: 14
            rowSpacing: 14
            Repeater {
                model: start.recent
                delegate: Item {
                    id: rec
                    required property string modelData
                    readonly property var info: Host.pageInfo(modelData)
                    width: start.cardW
                    height: 76
                    Rectangle {
                        anchors.fill: parent
                        radius: 18
                        color: recMark.hovered ? (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12)) : (Skin.panel ?? Qt.rgba(0.08, 0.08, 0.12, 0.52))
                        border.width: 1
                        border.color: Skin.rim ?? Qt.rgba(1, 1, 1, 0.11)
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }
                    Column {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 18; rightMargin: 18 }
                        spacing: 4
                        Text {
                            width: parent.width
                            text: rec.info.name || ""
                            color: Skin.ink ?? "#e6e8f0"
                            font.family: Skin.uiFont || "Inter"
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: start.value(rec.modelData) || rec.info.groupName || "Atom"
                            color: Skin.ink2 ?? "#a9b1d6"
                            font.family: Skin.uiFont || "Inter"
                            font.pixelSize: 13
                            elide: Text.ElideRight
                        }
                    }
                    FocusMark {
                        id: recMark
                        anchors.fill: parent
                        nav: start.nav
                        fkey: "s:r:" + rec.modelData
                        zone: "main"
                        actionKind: "page"
                        tip: rec.info.name || ""
                        help: rec.info.desc || ""
                        lensRadius: 18
                        onActivated: how => start.openPage(rec.modelData, how)
                    }
                }
            }
        }
    }
}
