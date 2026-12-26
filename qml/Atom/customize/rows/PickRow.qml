pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"

// One of many: what it is now; pressed, the list opens under it, with a line to look one up by when it's long. `fonts`: every font there
// is, each in its own letters.
SettingRow {
    id: row
    property bool open: false
    property string sought: ""
    readonly property var answers: row.spec.fonts ? row.c.fonts.map(f => [f, f]) : row.spec.of || c.answers(row.option)
    readonly property string now: (row.answers.find(a => a[0] === row.is) || ["", row.spec.fonts ? String(row.is) : ""])[1]
    readonly property var found: { const w = row.sought.trim().toLowerCase(); return w ? row.answers.filter(a => a[1].toLowerCase().indexOf(w) >= 0) : row.answers }
    Component.onCompleted: if (row.spec.fonts) row.c.askFonts()
    onOpenChanged: if (open) Qt.callLater(() => { const i = row.found.findIndex(a => a[0] === row.is); if (i >= 0) list.positionViewAtIndex(i, ListView.Center) }); else { row.sought = ""; find.text = "" }
    RowHead { id: head; row: row }
    Press {
        id: press
        y: head.height
        ui: row.ui
        width: row.width; height: row.ui.d(48)
        radius: row.ui.d(15)
        label: row.name + ": " + row.now
        line: row.line
        onPressed: row.open = !row.open
        Rectangle { anchors.fill: parent; radius: press.radius; color: press.lit || row.open ? row.ui.g2 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
        Label { anchors { left: parent.left; leftMargin: row.ui.d(16); right: sign.left; rightMargin: row.ui.d(8); verticalCenter: parent.verticalCenter } ui: row.ui; weight: Font.DemiBold; text: row.now || "Choose"; font.family: row.spec.fonts && row.now ? row.now : Tokens.font.ui }
        Sym { id: sign; anchors { right: parent.right; rightMargin: row.ui.d(14); verticalCenter: parent.verticalCenter } ui: row.ui; size: 21; text: "expand_more"; rotation: row.open ? 180 : 0; Behavior on rotation { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } } }
    }
    Column {
        y: press.y + press.height + row.ui.d(8)
        visible: row.open
        width: row.width
        spacing: row.ui.d(8)
        Field {
            id: find
            visible: row.open && row.answers.length > 12
            width: parent.width
            pal: row.ui.pal; ui: row.ui.k * 1.1
            placeholder: "Find one of " + row.answers.length
            onEdited: row.sought = text
            onEntered: if (row.found.length) row.take(row.found[0][0])
            onCancelled: { if (text) { text = ""; row.sought = "" } else row.open = false }
        }
        ListView {
            id: list
            width: parent.width
            height: Math.min(contentHeight, row.ui.d(288))
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: row.open ? row.found : []
            spacing: row.ui.d(3)
            delegate: Press {
                id: one
                required property var modelData
                ui: row.ui
                on: modelData[0] === row.is
                width: ListView.view.width; height: row.ui.d(38)
                radius: row.ui.d(11)
                ringGap: 0
                label: modelData[1]
                line: row.line
                Accessible.role: Accessible.RadioButton
                Accessible.checked: on
                onPressed: row.take(modelData[0])
                Rectangle { anchors.fill: parent; radius: one.radius; color: one.on ? row.ui.lens : one.lit ? row.ui.g2 : "transparent" }
                Label { anchors { fill: parent; leftMargin: row.ui.d(16); rightMargin: row.ui.d(10) } ui: row.ui; size: row.spec.fonts ? 17 : 15; weight: Font.DemiBold; text: one.modelData[1]; color: one.on ? row.ui.lensInk : row.ui.ink; font.family: row.spec.fonts ? one.modelData[1] : Tokens.font.ui }
            }
        }
        Label { visible: row.open && !row.found.length; ui: row.ui; dim: true; text: "Nothing by that name." }
    }
    function take(v) { row.open = false; row.give(v) }
}
