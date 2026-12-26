pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"

// Every font there is, each in its own letters (`mono`: only those whose letters are all as wide), and one from a file.
SettingRow {
    id: row
    property string sought: ""
    readonly property var all: row.spec.mono ? row.c.fonts.filter(f => row.c.monos.indexOf(f) >= 0) : row.c.fonts
    readonly property var found: { const w = row.sought.trim().toLowerCase(); return w ? row.all.filter(f => f.toLowerCase().indexOf(w) >= 0) : row.all }
    Component.onCompleted: row.c.askFonts()
    onAllChanged: Qt.callLater(row.show)
    function show() { const i = row.found.indexOf(row.is); if (i >= 0) list.positionViewAtIndex(i, ListView.Center) }
    Field {
        id: find
        width: row.width
        pal: row.ui.pal; ui: row.ui.k * 1.2
        placeholder: "Find a font"
        onEdited: row.sought = text
        onEntered: if (row.found.length) row.give(row.found[0])
        onCancelled: { text = ""; row.sought = "" }
    }
    ListView {
        id: list
        y: find.height + row.ui.d(12)
        width: row.width
        height: row.ui.d(row.found.length ? 630 : 0)
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        reuseItems: true
        model: row.found
        spacing: row.ui.d(6)
        delegate: Press {
            id: one
            required property string modelData
            ui: row.ui
            on: modelData === row.is
            width: ListView.view.width; height: row.ui.d(58)
            radius: row.ui.d(16)
            ringGap: 0
            label: modelData
            line: row.name + " in " + modelData + "."
            Accessible.role: Accessible.RadioButton
            Accessible.checked: on
            onPressed: row.give(modelData)
            Rectangle { anchors { fill: parent; margins: 1 } radius: one.radius; color: one.lit ? row.ui.g2 : row.ui.g1; border { width: one.on ? row.ui.d(2.5) : 0; color: row.ui.lens } }
            Label { id: name; anchors { left: parent.left; leftMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; size: 18; text: one.modelData; font.family: one.modelData; width: Math.min(implicitWidth, row.width * 0.56) }
            Label { anchors { left: name.right; leftMargin: row.ui.d(12); right: parent.right; rightMargin: row.ui.d(16); verticalCenter: parent.verticalCenter } ui: row.ui; dim: true; size: 16; text: row.spec.mono ? "0O 1lI {} =>" : "10:42 Volleyball"; font.family: one.modelData; horizontalAlignment: Text.AlignRight }
        }
    }
    Label { y: list.y; visible: !row.found.length; ui: row.ui; dim: true; text: row.all.length ? "No font by that name here." : "Looking for them…" }
    PushChip { y: list.y + list.height + row.ui.d(12); width: row.width; ui: row.ui; high: 48; radius: ui.d(16); icon: "upload_file"; text: "Install one from a file"; line: "It's installed for you alone, no password."; onPressed: row.host.run("addFont") }
}
