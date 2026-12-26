import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.kwin as KWin
import org.kde.plasma.core as PlasmaCore

// Atom's window switcher (Alt+Tab), which KWin runs: your windows as live pictures (`cards`) or as names, and a ring that glides to the
// one you're on. KWin gives it the windows, the screen and the keys; the plate is the Plasma Style's (Atom's own: plasma-style/) and the
// colours are the scheme's, so it follows the wallpaper with nothing to read: inside KWin there's no Tokens, no palette file.
// KWin keeps a switcher it has loaded until you log in again.
KWin.TabBoxSwitcher {
    id: box
    property bool cards: true
    readonly property var scr: box.screenGeometry
    readonly property real ui: Kirigami.Theme.defaultFont.pointSize > 0 ? Math.max(0.8, Math.min(1.6, Kirigami.Theme.defaultFont.pointSize / 10)) : 1
    function u(v) { return Math.round(v * box.ui) }

    PlasmaCore.Dialog {
        location: PlasmaCore.Types.Floating
        flags: Qt.ToolTip | Qt.X11BypassWindowManagerHint
        visible: box.visible
        x: box.scr.x + Math.round((box.scr.width - width) / 2)
        y: box.scr.y + Math.round((box.scr.height - height) / 2)
        onSceneGraphError: () => {}         // (without it, a graphics reset would end KWin)

        mainItem: Item {
            id: plate
            Kirigami.Theme.inherit: false
            Kirigami.Theme.colorSet: Kirigami.Theme.Window
            readonly property color ink: Kirigami.Theme.textColor
            readonly property color lens: Qt.tint(ink, Qt.rgba(Kirigami.Theme.highlightColor.r, Kirigami.Theme.highlightColor.g, Kirigami.Theme.highlightColor.b, 0.35))
            function wash(a) { return Qt.rgba(ink.r, ink.g, ink.b, a) }

            readonly property int edge: box.u(18)
            readonly property int gap: box.cards ? box.u(14) : box.u(4)
            // pictures: as wide as fits them all in at most three rows, never above their size on an empty desk
            readonly property int count: Math.max(1, list.count)
            readonly property real shape: box.scr.width > 0 ? box.scr.height / box.scr.width : 0.5625
            readonly property int caption: box.u(34)
            readonly property var plan: {
                if (!box.cards) return { cols: 1, w: box.u(420), h: box.u(48) }
                const most = Math.max(1, box.scr.width * 0.88 - 2 * edge), tall = Math.max(1, box.scr.height * 0.8 - 2 * edge)
                for (let w = box.u(236); w > box.u(120); w -= box.u(12)) {
                    const cols = Math.max(1, Math.min(count, Math.floor((most + gap) / (w + gap)))), rows = Math.ceil(count / cols), h = Math.round(w * shape) + caption
                    if (rows * (h + gap) - gap <= tall && (rows <= 3 || w <= box.u(140))) return { cols: Math.min(cols, Math.ceil(count / rows)), w: w, h: h }
                }
                const w = box.u(120)
                return { cols: Math.max(1, Math.min(count, Math.floor((most + gap) / (w + gap)))), w: w, h: Math.round(w * shape) + caption }
            }
            readonly property int rows: Math.ceil(count / plan.cols)
            width: Math.max(box.u(280), plan.cols * (plan.w + gap) - gap) + 2 * edge
            height: Math.min(box.scr.height * 0.84, rows * (plan.h + gap) - gap + 2 * edge)
            focus: true

            GridView {
                id: list
                x: plate.edge; y: plate.edge
                width: plate.plan.cols * cellWidth
                height: parent.height - 2 * plate.edge + plate.gap
                cellWidth: plate.plan.w + plate.gap
                cellHeight: plate.plan.h + plate.gap
                clip: contentHeight - plate.gap > height
                interactive: false
                model: box.model
                currentIndex: box.currentIndex
                keyNavigationWraps: true
                onCurrentIndexChanged: box.currentIndex = currentIndex
                highlightFollowsCurrentItem: false
                highlight: Rectangle {              // it glides from one to the next; at once as the switcher opens
                    readonly property Item on: list.currentItem
                    readonly property int out: box.cards ? box.u(5) : 0
                    property bool settled: false
                    Timer { interval: 60; running: box.visible; onTriggered: parent.settled = true }
                    Connections { target: box; function onVisibleChanged() { if (!box.visible) settled = false } }
                    x: on ? on.x - out : 0
                    y: on ? on.y - out : 0
                    width: plate.plan.w + 2 * out
                    height: plate.plan.h + 2 * out
                    radius: box.cards ? box.u(17) : box.u(14)
                    color: plate.wash(box.cards ? 0.08 : 0.12)
                    border { width: box.cards ? Math.max(2, box.u(2.5)) : 0; color: plate.lens }
                    Behavior on x { enabled: settled; NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic } }
                    Behavior on y { enabled: settled; NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic } }
                }
                delegate: Item {
                    id: one
                    required property int index
                    required property var model
                    readonly property bool on: GridView.isCurrentItem
                    width: plate.plan.w
                    height: plate.plan.h
                    Accessible.role: Accessible.ListItem
                    Accessible.name: String(one.model.caption)

                    Loader {
                        active: box.cards
                        width: parent.width
                        height: parent.height - plate.caption
                        sourceComponent: Item {
                            Rectangle { anchors.fill: parent; radius: box.u(12); color: plate.wash(0.07) }
                            KWin.WindowThumbnail {
                                anchors { fill: parent; margins: box.u(6) }
                                wId: one.model.windowId
                                opacity: one.model.minimized ? 0.6 : 1
                            }
                        }
                    }
                    Row {
                        id: words
                        readonly property int room: box.cards ? box.u(8) : box.u(14)
                        x: box.cards ? Math.max(room, Math.round((parent.width - width) / 2)) : room
                        y: box.cards ? parent.height - plate.caption + Math.round((plate.caption - height) / 2) + box.u(2) : Math.round((parent.height - height) / 2)
                        spacing: box.u(box.cards ? 8 : 12)
                        Kirigami.Icon { id: icon; width: box.u(box.cards ? 20 : 26); height: width; source: one.model.icon; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, one.width - 2 * words.room - icon.width - words.spacing - (shut.visible ? shut.width : 0))
                            text: one.model.caption
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: plate.ink
                            opacity: one.on ? 1 : 0.78
                            font { family: Kirigami.Theme.defaultFont.family; weight: Font.DemiBold; pixelSize: box.u(box.cards ? 13 : 15) }
                        }
                    }
                    MouseArea {
                        id: hand
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                        onClicked: mouse => { if (mouse.button === Qt.LeftButton) box.model.activate(one.index); else if (one.model.closeable) box.model.close(one.index) }
                    }
                    Rectangle {             // closes it
                        id: shut
                        visible: one.model.closeable && (hand.containsMouse || shutHand.containsMouse)
                        anchors { right: parent.right; rightMargin: box.u(8); top: parent.top; topMargin: box.cards ? box.u(8) : Math.round((parent.height - height) / 2) }
                        width: box.u(26); height: width; radius: width / 2
                        color: shutHand.containsMouse ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.backgroundColor
                        Kirigami.Icon { anchors.centerIn: parent; width: box.u(14); height: width; source: "window-close-symbolic"; color: shutHand.containsMouse ? Kirigami.Theme.backgroundColor : plate.ink }
                        MouseArea { id: shutHand; anchors.fill: parent; hoverEnabled: true; onClicked: box.model.close(one.index) }
                    }
                }
            }
            Text {
                visible: list.count === 0
                anchors.centerIn: parent
                text: "No open windows"
                color: plate.ink
                font { family: Kirigami.Theme.defaultFont.family; weight: Font.DemiBold; pixelSize: box.u(15) }
            }
            // (on the outer item: KWin's own keys move `currentIndex`, and the list wouldn't keep the focus the second time)
            Keys.onPressed: event => {
                const k = event.key
                if (k === Qt.Key_Left) list.moveCurrentIndexLeft()
                else if (k === Qt.Key_Right) list.moveCurrentIndexRight()
                else if (k === Qt.Key_Up) list.moveCurrentIndexUp()
                else if (k === Qt.Key_Down) list.moveCurrentIndexDown()
                else return
                event.accepted = true
            }
        }
    }
    onCurrentIndexChanged: list.currentIndex = box.currentIndex
}
