import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import Atom
import Atom.Native
import Rice

// The window switcher as it's set, for the Customize page's picture: your own last windows, live, with the ring on the second one, as Alt+Tab
// opens it. The real one is KWin's to run (kwin/atom_cards, which has these same measures).
SheetContent {
    id: self
    middle: true
    readonly property bool cards: (Tokens.chosen.value || {})["switcher.shows"] !== "names"
    readonly property int cap: 4
    // [{ icon, name, id: KWin's }], filled up with what a desktop has where fewer are open
    readonly property var shown: {
        const R = TaskManager.AbstractTasksModel, m = Windows.tasks, out = []
        for (let i = 0; i < m.count && out.length < self.cap; i++) {
            const at = m.index(i, 0), id = String((m.data(at, R.WinIdList) || [])[0] || "")
            if (m.data(at, R.IsWindow) === true && id) out.push({ icon: m.data(at, Qt.DecorationRole), name: String(m.data(at, Qt.DisplayRole) || ""), id: m.data(at, R.IsMinimized) === true ? "" : id })
        }
        for (const s of [["internet-web-browser", "Browser"], ["system-file-manager", "Files"], ["utilities-terminal", "Terminal"]])
            if (out.length < 3) out.push({ icon: s[0], name: s[1], id: "" })
        return out
    }
    readonly property int w: u(cards ? 190 : 380)
    readonly property int pic: Math.round(w * 0.5625)
    implicitWidth: cards ? shown.length * (w + u(14)) - u(14) : w
    implicitHeight: cards ? pic + u(34) : shown.length * u(52) - u(4)
    Repeater {
        model: self.shown
        Item {
            id: one
            required property int index
            required property var modelData
            readonly property bool on: index === 1
            x: self.cards ? index * (self.w + self.u(14)) : 0
            y: self.cards ? 0 : index * self.u(52)
            width: self.w
            height: self.cards ? self.implicitHeight : self.u(48)
            Rectangle {
                visible: one.on
                anchors { fill: parent; margins: self.cards ? -self.u(5) : 0 }
                radius: self.u(self.cards ? 17 : 14)
                color: C.alpha(self.pal.fg, self.cards ? 0.08 : 0.12)
                border { width: self.cards ? Math.max(2, self.u(2.5)) : 0; color: C.mix(self.pal.fg, self.pal.primary, 0.35) }
            }
            Rectangle {
                visible: self.cards
                width: parent.width; height: self.pic
                radius: self.u(12)
                color: C.alpha(self.pal.fg, 0.07)
                Kirigami.Icon { visible: !picture.ready; anchors.centerIn: parent; width: self.u(48); height: width; source: one.modelData.icon }
                WindowPicture {
                    id: picture
                    readonly property real shape: ready && streamSize.width > 0 ? streamSize.height / streamSize.width : 0.5625
                    readonly property real wide: Math.min(parent.width - self.u(12), (parent.height - self.u(12)) / shape)
                    anchors.centerIn: parent
                    width: wide; height: wide * shape
                    maxFps: 15
                    nodeId: ask.nodeId
                }
                TaskManager.ScreencastingRequest { id: ask; uuid: self.cards && self.visible ? one.modelData.id : "" }
            }
            Row {
                x: self.cards ? Math.max(self.u(8), Math.round((parent.width - width) / 2)) : self.u(14)
                y: self.cards ? self.pic + Math.round((self.u(34) - height) / 2) + self.u(2) : Math.round((parent.height - height) / 2)
                spacing: self.u(self.cards ? 8 : 12)
                Kirigami.Icon { id: icon; width: self.u(self.cards ? 20 : 26); height: width; source: one.modelData.icon; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, one.width - self.u(self.cards ? 16 : 28) - icon.width - parent.spacing)
                    text: one.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: self.pal.fg
                    opacity: one.on ? 1 : 0.78
                    font { family: Tokens.font.ui; weight: Font.DemiBold; pixelSize: self.u(self.cards ? 13 : 15) }
                }
            }
        }
    }
}
