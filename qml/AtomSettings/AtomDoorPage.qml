// A page that's a door (Customize, Atom Manager): a card for each part of what is behind it (doors.js), and the way in.
// Those pages are the desktop's own: AtomBackend.openCustomize / openManagerDoor.
import QtQuick
import QtQuick.Layouts
import AtomSkin 1.0
import AtomSettingsBackend 1.0
import "controls"
import "doors.js" as Doors

Item {
    id: doorPage

    required property var nav
    required property string doorId       // "atom_customize" | "atom_manager"

    readonly property bool isCustomize: doorId === "atom_customize"
    readonly property var cards: isCustomize ? Doors.customize(AtomBackend.features) : Doors.manager(AtomBackend.doors || ({}))
    function open(id) { if (isCustomize) AtomBackend.openCustomize(id); else AtomBackend.openManagerDoor(id) }

    implicitWidth: 1000
    implicitHeight: doorRow.implicitHeight + 26

    RowLayout {
        id: doorRow
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            topMargin: 26
        }
        spacing: 36

        // Left column: the cards, two by two
        Item {
            Layout.fillWidth: true
            Layout.minimumWidth: 230
            Layout.alignment: Qt.AlignTop
            implicitWidth: 640
            implicitHeight: cardGrid.implicitHeight

            Grid {
                id: cardGrid
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                }
                columns: width >= 540 ? 2 : 1
                columnSpacing: 14
                rowSpacing: 14

                Repeater {
                    model: doorPage.cards
                    delegate: Item {
                        id: mCard
                        required property int index
                        required property var modelData

                        width: (cardGrid.width - (cardGrid.columns - 1) * cardGrid.columnSpacing) / cardGrid.columns
                        height: Math.max(96, mRow.implicitHeight + 28)

                        Rectangle {
                            anchors.fill: parent
                            radius: 18
                            color: mMark.hovered ? (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12)) : (Skin.panel ?? Qt.rgba(0.08, 0.08, 0.12, 0.52))
                            border.width: 1
                            border.color: Skin.rim ?? Qt.rgba(1, 1, 1, 0.11)
                            Behavior on color { ColorAnimation { duration: 140 } }
                        }

                        RowLayout {
                            id: mRow
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                leftMargin: 18
                                rightMargin: 28
                            }
                            spacing: 16

                            Text {
                                Layout.preferredWidth: 40
                                Layout.alignment: Qt.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                text: mCard.modelData.glyph
                                color: Skin.ink2 ?? "#a9b1d6"
                                font.family: Skin.iconFont || "Material Symbols Rounded"
                                font.pixelSize: 36
                                font.variableAxes: ({ "opsz": 48, "wght": 400 })
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 4

                                Text {
                                    Layout.fillWidth: true
                                    text: mCard.modelData.name
                                    color: Skin.ink ?? "#e6e8f0"
                                    font.family: Skin.uiFont || "Inter"
                                    font.pixelSize: 17
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }

                                Text {
                                    Layout.fillWidth: true
                                    text: mCard.modelData.desc
                                    color: Skin.ink2 ?? "#a9b1d6"
                                    font.family: Skin.uiFont || "Inter"
                                    font.pixelSize: 14
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        Text {
                            anchors {
                                right: parent.right
                                top: parent.top
                                rightMargin: 14
                                topMargin: 12
                            }
                            text: "north_east"
                            color: Skin.ink2 ?? "#a9b1d6"
                            font.family: Skin.iconFont || "Material Symbols Rounded"
                            font.pixelSize: 17
                            font.variableAxes: ({ "opsz": 20, "wght": 400 })
                        }

                        FocusMark {
                            id: mMark
                            anchors.fill: parent
                            nav: doorPage.nav
                            fkey: "d:" + doorPage.doorId + ":" + mCard.modelData.id
                            zone: "main"
                            actionKind: "opt"
                            tip: mCard.modelData.name
                            help: mCard.modelData.desc
                            lensRadius: 18
                            onActivated: doorPage.open(mCard.modelData.id)
                        }
                    }
                }
            }
        }

        // Right side column: primary open pill + shortcut keys
        ColumnLayout {
            readonly property real sideW: Math.min(380, Math.max(270, Math.round(doorRow.width * 0.42)))
            Layout.preferredWidth: sideW
            Layout.minimumWidth: 230
            Layout.maximumWidth: 380
            Layout.fillWidth: false
            Layout.alignment: Qt.AlignTop
            spacing: 10

            AtomPill {
                Layout.fillWidth: true
                nav: doorPage.nav
                fkey: "d:" + doorPage.doorId
                zone: "main"
                glyph: "north_east"
                text: doorPage.isCustomize ? "Customize the desktop" : "Open Atom Manager"
                tip: text
                help: doorPage.isCustomize ? "It takes the desktop's place; Esc there comes back here." : "It opens in the launcher; Esc there comes back here."
                primaryStyle: true
                fillFullWidth: true
                onTriggered: doorPage.open("")
            }

            // Shortcut hint strip
            Row {
                Layout.alignment: Qt.AlignHCenter
                Layout.topMargin: 2
                Layout.bottomMargin: 12
                spacing: 6

                Repeater {
                    model: doorPage.isCustomize ? ["Meta", "Shift", "W"] : ["F1"]
                    delegate: Row {
                        required property int index
                        required property string modelData
                        spacing: 6

                        Text {
                            visible: index > 0
                            anchors.verticalCenter: parent.verticalCenter
                            text: "+"
                            color: Skin.ink2 ?? "#a9b1d6"
                            font.family: Skin.uiFont || "Inter"
                            font.pixelSize: 13
                        }

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: kLab.implicitWidth + 14
                            height: 22
                            radius: 6
                            color: Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12)

                            Text {
                                id: kLab
                                anchors.centerIn: parent
                                text: modelData
                                color: Skin.ink ?? "#e6e8f0"
                                font.family: Skin.uiFont || "Inter"
                                font.pixelSize: 12
                                font.weight: Font.DemiBold
                            }
                        }
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "anywhere"
                    color: Skin.ink2 ?? "#a9b1d6"
                    font.family: Skin.uiFont || "Inter"
                    font.pixelSize: 14
                }
            }
        }
    }
}
