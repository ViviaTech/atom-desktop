// Atom › Features page matching guide/09-atom-features.jpg & settings-final.html.
// One FeatureRow per feature of Atom's own, then per optional module.
import QtQuick
import QtQuick.Layouts
import AtomSkin 1.0
import AtomSettingsBackend 1.0
import "controls"

Item {
    id: featuresPage

    required property var nav

    readonly property var featureList: AtomBackend.features || []
    readonly property var natives: featureList.filter(f => !f.isModule)
    readonly property var optionals: featureList.filter(f => f.isModule)

    implicitWidth: 1000
    implicitHeight: pageCol.implicitHeight

    ColumnLayout {
        id: pageCol
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
        }
        spacing: 0

        // Section 1: This machine
        Item {
            id: secMachine
            Layout.fillWidth: true
            Layout.topMargin: 34
            implicitHeight: machineCol.implicitHeight

            ColumnLayout {
                id: machineCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                }
                spacing: 10

                Text {
                    Layout.bottomMargin: 8
                    text: "This machine"
                    color: Skin.ink ?? "#e6e8f0"
                    font.family: Skin.wideFont || "Hubot Sans"
                    font.pixelSize: 24
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wdth": 108, "wght": 600 })
                }

                Repeater {
                    model: featuresPage.natives.length      // (by count: a pick keeps the rows that are there)
                    delegate: FeatureRow {
                        required property int index
                        Layout.fillWidth: true
                        Layout.maximumWidth: 1000
                        nav: featuresPage.nav
                        feature: featuresPage.natives[index] || ({})
                        sectionItem: secMachine
                    }
                }
            }
        }

        // Section 2: the optional modules and the user's own
        Item {
            id: secOptional
            Layout.fillWidth: true
            Layout.topMargin: 34
            implicitHeight: optionalCol.implicitHeight

            ColumnLayout {
                id: optionalCol
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                }
                spacing: 10

                Text {
                    Layout.bottomMargin: 8
                    text: "Optional modules"
                    color: Skin.ink ?? "#e6e8f0"
                    font.family: Skin.wideFont || "Hubot Sans"
                    font.pixelSize: 24
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wdth": 108, "wght": 600 })
                }

                Repeater {
                    model: featuresPage.optionals.length      // (by count: a pick keeps the rows that are there)
                    delegate: FeatureRow {
                        required property int index
                        Layout.fillWidth: true
                        Layout.maximumWidth: 1000
                        nav: featuresPage.nav
                        feature: featuresPage.optionals[index] || ({})
                        sectionItem: secOptional
                    }
                }

                Text {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 1000
                    Layout.topMargin: 4
                    text: "Add what somebody made, or your own, with: atom addon add PATH. It says what it brings, and asks, before anything of it runs."
                    color: Skin.ink2 ?? "#a9b1d6"
                    font.family: Skin.uiFont || "Inter"
                    font.pixelSize: 14
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
