import QtQuick
import Atom
import Rice

// The Theme page's Modules: the optional modules there is something of to see (a widget on the bar, or an option with
// `"look": true` in its addon.json): on or off, and those options (switches, choices with their colours). Everything
// else about a module is in Atom Settings, on a page of its own, and so are the modules with no look at all
// (atom/modules.py).
Column {
    id: mm
    required property Item studio
    readonly property var lk: studio.look
    function d(px) { return studio.d(px) }
    readonly property var mods: studio.model.lookModules
    readonly property var missingBar: studio.model.missingBarModules || []
    width: studio.mainWidth
    spacing: d(22)

    Text {
        visible: !mm.mods.length
        text: "None of your modules shows on the desktop."
        color: mm.lk.fgDim
        font.family: Tokens.font.ui; font.pixelSize: mm.d(17)
    }

    Repeater {
        model: mm.mods
        Rectangle {
            id: card
            required property var modelData
            readonly property var mod: modelData
            readonly property var mDraft: { mm.studio.model.draft; return mm.studio.model.modDraft(mod.id) }
            readonly property bool modOn: mDraft.enabled !== undefined ? !!mDraft.enabled : !!mod.on
            readonly property var cfg: Object.assign({}, mod.values || {}, mDraft.config || {})
            readonly property var looks: (mod.options || []).filter(o => o.look)
            readonly property bool hasMore: (mod.options || []).some(o => !o.look && !o.hidden)
            readonly property color accentCol: mod.accent ? mod.accent : mm.lk.primary
            width: mm.width
            implicitHeight: cardCol.implicitHeight + mm.d(40)
            radius: mm.d(22)
            color: C.alpha(mm.lk.surfaceLowest, modOn ? 0.62 : 0.42)
            border.width: mm.d(1.5)
            border.color: modOn ? C.alpha(accentCol, 0.42) : C.alpha(mm.lk.fg, 0.12)
            opacity: modOn ? 1.0 : 0.72
            Behavior on opacity { NumberAnimation { duration: Tokens.ms(220) } }
            Behavior on border.color { ColorAnimation { duration: Tokens.ms(220) } }

            Column {
                id: cardCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: mm.d(22) }
                spacing: mm.d(18)

                // Header: icon badge + name/line + master On/Off toggle
                Item {
                    width: parent.width
                    height: Math.max(mm.d(56), titleCol.implicitHeight)
                    Row {
                        anchors.left: parent.left
                        anchors.right: modSwitch.left
                        anchors.rightMargin: mm.d(18)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: mm.d(16)

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: mm.d(46); height: width; radius: mm.d(14)
                            color: C.alpha(card.accentCol, 0.18)
                            border.width: mm.d(1)
                            border.color: C.alpha(card.accentCol, 0.35)
                            Text {
                                anchors.centerIn: parent
                                text: card.mod.icon || "extension"
                                color: card.accentCol
                                font.family: Tokens.font.icons
                                font.pixelSize: mm.d(24)
                            }
                        }

                        Column {
                            id: titleCol
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - mm.d(62))
                            spacing: mm.d(4)
                            Row {
                                spacing: mm.d(10)
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: card.mod.name
                                    color: mm.lk.fg
                                    font.family: mm.studio.wideFamily
                                    font.variableAxes: mm.studio.wideAxes(110, 600)
                                    font.pixelSize: mm.d(22)
                                }
                                Rectangle {
                                    visible: !card.mod.own || !card.mod.here
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: badgeT.implicitWidth + mm.d(16); height: mm.d(22); radius: height / 2
                                    color: !card.mod.own ? C.alpha(mm.lk.primary, 0.18) : C.alpha(mm.lk.fg, 0.10)
                                    Text {
                                        id: badgeT
                                        anchors.centerIn: parent
                                        text: !card.mod.own ? "Custom" : "Not detected"
                                        color: !card.mod.own ? mm.lk.primary : mm.lk.fgDim
                                        font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mm.d(11.5)
                                    }
                                }
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: card.mod.line || ""
                                color: mm.lk.fgDim
                                font.family: Tokens.font.ui; font.pixelSize: mm.d(14.5)
                            }
                        }
                    }

                    StudioToggle {
                        id: modSwitch
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        studio: mm.studio
                        fkey: "mod:on:" + card.mod.id
                        text: card.modOn ? "On" : "Off"
                        chosen: card.modOn
                        desc: "<b>" + card.mod.name + "</b> " + (card.mod.line || "Toggle this module on or off.")
                        onActivated: { mm.studio.model.setModuleEnabled(card.mod.id, !card.modOn); mm.studio.relensSoon() }
                    }
                }

                // Its look
                Column {
                    visible: card.modOn && (card.looks.length > 0 || card.hasMore)
                    width: parent.width
                    spacing: mm.d(14)

                    Rectangle { width: parent.width; height: 1; color: C.alpha(mm.lk.fg, 0.10) }

                    // Choice options (each its own labelled chip group, e.g. a meter's colours)
                    Repeater {
                        model: card.looks.filter(o => o.kind === "choice")
                        Column {
                            id: choiceRow
                            required property var modelData
                            readonly property var opt: modelData
                            readonly property string curVal: String(card.cfg[opt.id])
                            width: parent.width
                            spacing: mm.d(8)

                            StudioCap { studio: mm.studio; text: choiceRow.opt.name }
                            Flow {
                                width: parent.width
                                spacing: mm.d(10)
                                Repeater {
                                    model: choiceRow.opt.of
                                    StudioChip {
                                        required property string modelData
                                        studio: mm.studio
                                        fkey: "mod:" + card.mod.id + ":" + choiceRow.opt.id + ":" + modelData
                                        text: choiceRow.opt.names[modelData]
                                        dots: (choiceRow.opt.dots || {})[modelData] || []
                                        chosen: choiceRow.curVal === modelData
                                        desc: "<b>" + text + "</b> " + (choiceRow.opt.line || "")
                                        onActivated: mm.studio.model.setModuleOption(card.mod.id, choiceRow.opt.id, modelData)
                                    }
                                }
                            }
                        }
                    }

                    // Boolean options (clean toggle chip strip)
                    Flow {
                        visible: boolRep.count > 0 || card.hasMore
                        width: parent.width
                        spacing: mm.d(10)
                        Repeater {
                            id: boolRep
                            model: card.looks.filter(o => o.kind === "switch")
                            StudioChip {
                                required property var modelData
                                readonly property bool val: !!card.cfg[modelData.id]
                                studio: mm.studio
                                fkey: "mod:" + card.mod.id + ":" + modelData.id
                                icon: val ? "check" : ""
                                text: modelData.name
                                chosen: val
                                desc: "<b>" + modelData.name + "</b> " + (modelData.line || "")
                                act: val ? "Turn off" : "Turn on"
                                onActivated: mm.studio.model.setModuleOption(card.mod.id, modelData.id, !val)
                            }
                        }
                        StudioChip {
                            visible: card.hasMore
                            studio: mm.studio
                            fkey: "mod:" + card.mod.id + ":settings"
                            icon: "tune"
                            text: "More in Settings"
                            desc: "<b>" + card.mod.name + "</b> Its other options, " + (card.mod.options || []).filter(o => !o.look && !o.hidden).map(o => o.name.toLowerCase()).slice(0, 3).join(", ") + ", are in Settings."
                            act: "Open"
                            onActivated: mm.studio.model.openSettings("atom_module_" + card.mod.id)
                        }
                    }
                }
            }
        }
    }

    // Notice when an enabled module isn't mounted on the panel yet
    Rectangle {
        visible: mm.missingBar.length > 0
        width: mm.width
        implicitHeight: noteRow.implicitHeight + mm.d(28)
        radius: mm.d(16)
        color: C.alpha(mm.lk.primary, 0.14)
        border.width: mm.d(1)
        border.color: C.alpha(mm.lk.primary, 0.35)
        Row {
            id: noteRow
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: mm.d(18) }
            spacing: mm.d(12)
            Text { anchors.verticalCenter: parent.verticalCenter; text: "info"; color: mm.lk.primary; font.family: Tokens.font.icons; font.pixelSize: mm.d(20) }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - mm.d(36)
                wrapMode: Text.Wrap
                text: "Not on your taskbar yet: " + mm.missingBar.join(", ") + ". Right-click the bar, <b>Edit Taskbar…</b>, and bring them in from the Widgets shelf."
                textFormat: Text.StyledText
                color: mm.lk.fg
                font.family: Tokens.font.ui; font.pixelSize: mm.d(13.5)
            }
        }
    }
}
