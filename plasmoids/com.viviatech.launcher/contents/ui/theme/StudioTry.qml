import QtQuick
import Atom
import Rice

// The Theme page's Taskbar and Materials: what the screen being edited wears now, and the way to the look deck, where it's tried on
// the desktop itself (Atom look/LookDeck.qml). Enter on the section, or its button here, goes there. (What's ON a taskbar is
// arranged in the taskbar editor.)
Column {
    id: tr
    required property Item studio
    readonly property var lk: studio.look
    readonly property var model: studio.model
    readonly property bool bar: studio.section === "taskbar"
    function d(px) { return studio.d(px) }
    width: studio.mainWidth
    spacing: d(26)

    Row {
        spacing: tr.studio.cd(40)
        LookCard {
            id: desk
            studio: tr.studio
            look: ({ layout: tr.model.deskLook.layout.filter(e => tr.model.target === "all" || e.name === tr.model.target) })
            width: Math.min(tr.d(560), tr.width * 0.5); height: width * (scrs.length > 1 ? 0.42 : 0.62)
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: tr.width - desk.width - parent.spacing
            spacing: tr.d(24)
            Text {
                width: Math.min(parent.width, tr.d(520))
                wrapMode: Text.WordWrap
                lineHeight: 1.3
                text: tr.bar ? "Its style, corners, spacing, size and material, tried on your own taskbar: what you light is worn at once, and Undo takes it back."
                             : "What the taskbar, the launcher, the panels, windows and the keyboard are made of, tried on the real ones: what you light is worn at once, and Undo takes it back."
                color: tr.lk.fg; font.family: Tokens.font.ui; font.pixelSize: tr.d(18)
            }
            Repeater {
                model: tr.bar ? [] : tr.model.places
                Row {
                    id: worn
                    required property var modelData
                    spacing: tr.d(10)
                    Text { width: tr.d(110); text: worn.modelData.name; color: tr.lk.fgDim; font.family: Tokens.font.ui; font.pixelSize: tr.d(16) }
                    Text { text: (tr.model.draft, tr.model.materialsOn([worn.modelData.id])).join(", "); color: tr.lk.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: tr.d(16) }
                }
            }
            Row {
                spacing: tr.studio.cd(14)
                StudioChip {
                    studio: tr.studio
                    fkey: "try:" + tr.studio.section
                    icon: "style"
                    text: "Try it on"
                    act: "Try it on"
                    desc: "<b>Try it on</b> The launcher makes way, and the choices come up over your desktop."
                    onActivated: tr.studio.tryOn(tr.studio.section)
                }
                StudioChip {
                    visible: tr.bar && !!tr.model.barNow
                    studio: tr.studio
                    fkey: "try:arrange"
                    icon: "dashboard_customize"
                    text: "Arrange what's on it"
                    act: "Open the editor"
                    desc: "<b>Arrange what's on it</b> The taskbar editor: add, move and remove what's on the bar."
                    onActivated: tr.model.editBar()
                }
            }
        }
    }
}
