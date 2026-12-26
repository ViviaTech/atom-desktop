// Atom › a module's own page (`atom_module_<id>`): on or off, then its options by section, from its addon.json.
// The options that change what you see are the Customize page's (`"look": true` there): a door at the end leads to them.
// Edits stage into AtomBackend.dirty and commit via the footer's explicit Apply pill.
import QtQuick
import QtQuick.Layouts
import AtomSkin 1.0
import AtomSettingsBackend 1.0
import "controls"

Item {
    id: modPage

    required property var nav
    required property string moduleId

    readonly property var mod: (AtomBackend.modules || ({}))[moduleId] || ({})
    readonly property var feature: (AtomBackend.features || []).find(f => f.id === moduleId) || null
    readonly property var sections: mod.sections || []

    implicitWidth: 1000
    implicitHeight: pageCol.implicitHeight

    ColumnLayout {
        id: pageCol
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 0

        Item {
            id: secMode
            Layout.fillWidth: true
            Layout.topMargin: 26
            visible: modPage.feature !== null
            implicitHeight: modeRow.implicitHeight

            FeatureRow {
                id: modeRow
                width: Math.min(parent.width, 1000)
                nav: modPage.nav
                feature: modPage.feature || ({})
                titleText: "On or off"
                showsPage: false
                sectionItem: secMode
            }
        }

        Repeater {
            model: modPage.sections.length          // (by count: an edit keeps the rows that are there)
            delegate: Item {
                id: sec
                required property int index
                readonly property var data_: modPage.sections[index] || ({})
                readonly property var options: data_.options || []

                Layout.fillWidth: true
                Layout.topMargin: 34
                implicitHeight: secCol.implicitHeight

                ColumnLayout {
                    id: secCol
                    anchors { left: parent.left; right: parent.right; top: parent.top }
                    spacing: 10

                    Text {
                        Layout.bottomMargin: 8
                        text: String(sec.data_.name || "Options")
                        color: Skin.ink ?? "#e6e8f0"
                        font.family: Skin.wideFont || "Hubot Sans"
                        font.pixelSize: 24
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wdth": 108, "wght": 600 })
                    }

                    Repeater {
                        model: sec.options.length
                        delegate: AtomOptionRow {
                            required property int index
                            readonly property string path: "modules." + modPage.moduleId + ".config." + option.id
                            Layout.fillWidth: true
                            Layout.maximumWidth: 1000
                            nav: modPage.nav
                            option: sec.options[index] || ({})
                            value: AtomBackend.values[path] ?? option.default
                            fkey: "mod:" + modPage.moduleId + ":" + option.id
                            sectionItem: sec
                            onPicked: next => AtomBackend.set(path, next)
                        }
                    }
                }
            }
        }

        Item {
            id: secLook
            Layout.fillWidth: true
            Layout.topMargin: 34
            visible: modPage.mod.looks === true
            implicitHeight: lookRow.implicitHeight

            AtomListRow {
                id: lookRow
                width: Math.min(parent.width, 1000)
                nav: modPage.nav
                fkey: "mod:" + modPage.moduleId + ":look"
                glyph: "palette"
                title: "How it looks"
                subtitle: "Everything of it you see on the desktop is on the Customize page"
                trailingGlyph: "north_east"
                sectionItem: secLook
                onTriggered: AtomBackend.openCustomize("addons/" + modPage.moduleId)
            }
        }
    }
}
