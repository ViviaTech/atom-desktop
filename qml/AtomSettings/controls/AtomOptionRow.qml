// One option of a module (an entry of module.json's `config`), as a card: its name and what it does, and the control its
// type asks for. A switch is the whole card; choices are chips under the words; a number is a ruler; text a field.
import QtQuick
import QtQuick.Layouts
import AtomSkin 1.0

Item {
    id: row

    required property var nav
    required property var option            // {key, label, desc, type, default, options?, min?, max?, step?, placeholder?, limit?, retries?}
    required property var value
    property string fkey: ""
    property Item sectionItem: null

    readonly property string kind: String(option.type || "bool")
    readonly property bool isSwitch: kind === "bool"
    readonly property bool isChoice: kind === "choice"
    readonly property bool isNumber: kind === "int" || kind === "number"

    signal picked(var next)

    implicitWidth: 1000
    implicitHeight: col.implicitHeight + 32

    Rectangle {
        anchors.fill: parent
        radius: 16
        color: row.isSwitch && fm.hovered ? (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12)) : (Skin.glass ?? Qt.rgba(1, 1, 1, 0.07))
        border.width: 1
        border.color: Skin.rim ?? Qt.rgba(1, 1, 1, 0.11)

        Behavior on color { ColorAnimation { duration: 140 } }
    }

    FocusMark {
        id: fm
        anchors.fill: parent
        nav: row.nav
        fkey: row.isSwitch ? row.fkey : ""
        actionKind: "tog"
        tip: String(row.option.label || "")
        help: row.value === true ? "On" : "Off"
        chosen: row.value === true
        focusEnabled: row.isSwitch
        sectionItem: row.sectionItem
        onActivated: row.picked(row.value !== true)
    }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16; leftMargin: 20; rightMargin: 20 }
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 28

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 4

                Text {
                    Layout.fillWidth: true
                    text: String(row.option.label || "")
                    color: Skin.ink ?? "#e6e8f0"
                    font.family: Skin.uiFont || "Inter"
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    wrapMode: Text.WordWrap
                }
                Text {
                    Layout.fillWidth: true
                    Layout.maximumWidth: 780        // (a line of it stays short enough to read)
                    visible: text.length > 0
                    text: String(row.option.desc || "")
                    color: Skin.ink2 ?? "#a9b1d6"
                    font.family: Skin.uiFont || "Inter"
                    font.pixelSize: 14
                    lineHeight: 1.3
                    wrapMode: Text.WordWrap
                }
            }

            AtomSwitch {
                visible: row.isSwitch
                Layout.alignment: Qt.AlignVCenter
                checked: row.value === true
            }

            Loader {
                active: !row.isSwitch && !row.isChoice && !row.isNumber
                visible: active
                Layout.alignment: Qt.AlignVCenter
                sourceComponent: AtomField {
                    nav: row.nav
                    fkey: row.fkey
                    tip: String(row.option.label || "")
                    help: typing ? "Enter keeps it, Esc puts it back." : "Type it in."
                    value: String(row.value ?? "")
                    placeholder: String(row.option.placeholder || "")
                    limit: Number(row.option.limit || 200)
                    retries: row.option.retries === true
                    sectionItem: row.sectionItem
                    onEdited: text => row.picked(text)
                }
            }
        }

        Loader {
            active: row.isChoice
            visible: active
            Layout.fillWidth: true
            sourceComponent: Flow {
                spacing: 8

                Repeater {
                    model: row.option.options || []
                    delegate: AtomChip {
                        required property var modelData
                        nav: row.nav
                        fkey: row.fkey + ":" + modelData.value
                        text: String(modelData.label || modelData.value)
                        tip: String(row.option.label || "") + ": " + text
                        small: true
                        selected: String(row.value ?? "") === String(modelData.value)
                        groupTag: row.fkey
                        sectionItem: row.sectionItem
                        onChosen: row.picked(modelData.value)
                    }
                }
            }
        }

        Loader {
            active: row.isNumber
            visible: active
            Layout.fillWidth: true
            Layout.maximumWidth: 760
            sourceComponent: AtomRuler {
                nav: row.nav
                fkey: row.fkey
                tip: String(row.option.label || "")
                value: Number(row.value ?? row.option.default ?? 0)
                minValue: Number(row.option.min ?? 0)
                maxValue: Number(row.option.max ?? 100)
                step: Number(row.option.step ?? 1)
                decimals: (String(row.option.step ?? 1).split(".")[1] || "").length
                unitSuffix: String(row.option.unit || "")
                defaultNote: "Usual " + Number(row.option.default ?? 0).toFixed(decimals) + unitSuffix
                sectionItem: row.sectionItem
                onAdjusted: next => row.picked(next)
            }
        }
    }
}
