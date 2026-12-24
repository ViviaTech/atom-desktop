pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import org.kde.kirigami as Kirigami
import Rice
import AtomBar
import "../model.js" as L

// The Widgets shelf (the taskbar editor's left; atom/widgets.py's catalog): Atom's widgets, the modules', the buttons
// (atom/buttons.py: one widget, a row for each) and every other installed one (KDE's, third party), then KDE's store. A click (A, Enter) brings one in after the focused
// island and hands it to you to place; a drag brings it in where it's dropped. A module that's off says so: picking
// it turns the module on.
Item {
    id: shelf
    required property var host                  // the EditorWindow
    readonly property var w: shelf.host
    readonly property int count: list.count

    x: shelf.w.box.x + shelf.w.sideM - (1 - shelf.shown) * shelf.w.d(28)
    y: shelf.w.box.y
    width: shelf.w.shelfW
    height: shelf.w.shelfH
    readonly property real shown: shelf.w.enter(160, 560)
    opacity: shelf.shown

    readonly property var rows: {
        const ws = (Editor.catalog.widgets || []).slice()
        ws.push({ id: "_store", name: "Get new widgets…", description: "", icon: "get-hot-new-stuff", symbol: "download",
                  group: "store", module: "", enabled: true, tray: false })
        return ws
    }
    readonly property var groupNames: ({ atom: "Atom", module: "Modules", button: "Buttons", kde: "KDE and others", store: " " })
    // plugins on the edited bar (a row says "on the bar")
    readonly property var inBar: {
        void Editor.rev
        const b = shelf.w.bar, out = {}
        if (b) {
            void b.slotsRev
            for (const id in b.slots) {
                const s = b.slots[id], where = L.locate(b.model, Number(id))
                const which = s && s.applet ? s.applet.configuration.button : ""
                if (s && s.applet && where && !where.stash)
                    out[s.applet.pluginName + (which && s.applet.pluginName === "com.viviatech.button" ? "#" + which : "")] = true
            }
        }
        return out
    }
    // the rows as a ListModel (sections need roles)
    ListModel { id: rowModel }
    onRowsChanged: {
        rowModel.clear()
        for (const r of shelf.rows)
            rowModel.append({ wid: r.id, name: r.name, about: r.description || "", icon: r.icon || "", symbol: r.symbol || "", group: r.group,
                              module: r.module || "", live: r.enabled !== false })
    }
    Component.onCompleted: shelf.rowsChanged()

    // for a screen reader: the row the keys are on
    readonly property string heard: {
        const r = shelf.rows[shelf.w.widgetIndex]
        return r ? r.name + (r.enabled === false ? ", off: Enter turns it on" : shelf.inBar[r.id] ? ", on the bar" : "") + (r.description ? ". " + r.description : "") : ""
    }
    function activate(i) {
        const r = shelf.rows[i]
        if (!r)
            return
        if (r.id === "_store") {
            Editor.done()
            Editor.run("barstore", ["knewstuff-dialog6", "plasmoids.knsrc"])
            return
        }
        if (r.module && !r.enabled) {
            Editor.rice("barmodule", ["modules", "enable", r.module])
            return
        }
        shelf.w.bringIn(r, null, false)
    }
    function key(k) {
        const n = shelf.rows.length
        if (k === Qt.Key_Up) {
            if (shelf.w.widgetIndex > 0) shelf.w.widgetIndex--
            else if (shelf.w.keyToward === Qt.Key_Up) shelf.w.zone = "bench"
        } else if (k === Qt.Key_Down) {
            if (shelf.w.widgetIndex < n - 1) shelf.w.widgetIndex++
            else if (shelf.w.keyToward === Qt.Key_Down) shelf.w.zone = "bench"
        } else if (k === Qt.Key_Right) {
            shelf.w.zone = shelf.w.atRight ? "bench" : "room"
        } else if (k === Qt.Key_Left) {
            if (shelf.w.atLeft) shelf.w.zone = "bench"
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
            shelf.activate(shelf.w.widgetIndex)
        }
    }

    RectangularShadow {
        anchors.fill: panel
        radius: panel.radius
        blur: shelf.w.d(48)
        offset: Qt.vector2d(0, shelf.w.d(20))
        color: C.alpha("#000000", 0.22)
    }
    Rectangle {
        id: panel
        anchors.fill: parent
        radius: shelf.w.d(26)
        color: shelf.w.panelColor
        border.width: 1
        border.color: shelf.w.rim
    }
    Text {
        id: title
        x: shelf.w.d(22)
        y: shelf.w.d(26)
        text: "Widgets"
        font.family: shelf.w.wide
        font.pixelSize: shelf.w.d(22)
        font.weight: 650
        font.variableAxes: ({ "wdth": 112, "wght": 650 })
        color: shelf.w.ink
    }
    Text {
        anchors.right: parent.right
        anchors.rightMargin: shelf.w.d(24)
        anchors.baseline: title.baseline
        visible: !Editor.catalogReady
        text: "Looking…"
        font.family: shelf.w.sans
        font.pixelSize: shelf.w.d(13)
        color: shelf.w.ink2
    }

    ListView {
        id: list
        x: shelf.w.d(10)
        y: title.y + title.height + shelf.w.d(12)
        width: parent.width - 2 * shelf.w.d(10)
        height: parent.height - y - shelf.w.d(14)
        clip: true
        model: rowModel
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: shelf.w.widgetIndex
        highlightFollowsCurrentItem: false
        onCurrentIndexChanged: list.positionViewAtIndex(list.currentIndex, ListView.Contain)
        section.property: "group"
        section.delegate: Item {
            id: sec
            required property string section
            width: list.width
            height: sec.section === "store" ? shelf.w.d(14) : shelf.w.d(40)
            Text {
                visible: sec.section !== "store"
                x: shelf.w.d(12)
                anchors.bottom: parent.bottom
                anchors.bottomMargin: shelf.w.d(9)
                text: (shelf.groupNames[sec.section] || sec.section).toUpperCase()
                font.family: shelf.w.sans
                font.pixelSize: Math.max(8, shelf.w.d(11.5))
                font.weight: Font.DemiBold
                font.letterSpacing: shelf.w.d(1.2)
                color: shelf.w.ink2
            }
        }
        delegate: Item {
            id: row
            required property int index
            required property string wid
            required property string name
            required property string about
            required property string icon
            required property string symbol
            required property string group
            required property bool live
            readonly property var r: shelf.rows[row.index] || ({})
            readonly property bool focused: shelf.w.zone === "widgets" && shelf.w.widgetIndex === row.index
            readonly property bool off: !row.live
            readonly property bool store: row.wid === "_store"
            Accessible.role: Accessible.Button
            Accessible.name: row.name
            Accessible.description: [row.about, note.text].filter(w => w).join(". ")
            Accessible.onPressAction: shelf.activate(row.index)
            width: list.width
            height: shelf.w.d(row.about ? 58 : 50)
            Rectangle {
                anchors.fill: parent
                radius: shelf.w.d(14)
                color: row.focused ? shelf.w.glass2 : area.containsMouse ? shelf.w.glass1 : "transparent"
                border.width: row.focused ? shelf.w.d(2) : 0
                border.color: shelf.w.lens
            }
            Rectangle {
                id: tile
                x: shelf.w.d(12)
                anchors.verticalCenter: parent.verticalCenter
                width: shelf.w.d(32)
                height: width
                radius: shelf.w.d(9)
                color: shelf.w.glass2
                opacity: row.off ? 0.45 : 1
                Kirigami.Icon {
                    anchors.centerIn: parent
                    width: shelf.w.d(20)
                    height: width
                    visible: !row.symbol
                    source: row.icon || "plasma"
                    Kirigami.Theme.inherit: false           // (one-colour icons take their ink from here)
                    Kirigami.Theme.textColor: shelf.w.ink
                }
                Text {
                    anchors.centerIn: parent
                    visible: !!row.symbol
                    text: row.symbol
                    font.family: Tokens.font.icons
                    font.pixelSize: shelf.w.d(20)
                    color: row.store ? shelf.w.primary : shelf.w.ink
                }
            }
            Column {
                anchors.left: tile.right
                anchors.leftMargin: shelf.w.d(14)
                anchors.right: note.left
                anchors.rightMargin: shelf.w.d(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: shelf.w.d(1)
                opacity: row.off ? 0.6 : 1
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: row.name
                    font.family: shelf.w.sans
                    font.pixelSize: shelf.w.d(15.5)
                    font.weight: Font.Medium
                    color: row.store ? shelf.w.primary : shelf.w.ink
                }
                Text {              // what it is
                    width: parent.width
                    visible: row.about !== ""
                    elide: Text.ElideRight
                    text: row.about
                    font.family: shelf.w.sans
                    font.pixelSize: shelf.w.d(12.5)
                    color: shelf.w.ink2
                }
            }
            Text {
                id: note
                anchors.right: parent.right
                anchors.rightMargin: shelf.w.d(12)
                anchors.verticalCenter: parent.verticalCenter
                text: row.off ? (row.focused ? "turn on" : "off") : shelf.inBar[row.wid] ? "on the bar" : ""
                font.family: shelf.w.sans
                font.pixelSize: shelf.w.d(13)
                color: shelf.w.ink2
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                preventStealing: true
                property point pressAt: Qt.point(0, 0)
                property bool dragged: false
                onPressed: mouse => {
                    area.pressAt = Qt.point(mouse.x, mouse.y)
                    area.dragged = false
                    shelf.w.zone = "widgets"
                    shelf.w.widgetIndex = row.index
                }
                onPositionChanged: mouse => {
                    if (!area.pressed || row.store || row.off)
                        return
                    if (!area.dragged && Math.hypot(mouse.x - area.pressAt.x, mouse.y - area.pressAt.y) > shelf.w.d(8)) {
                        area.dragged = true
                        shelf.w.dragging = { name: row.name, icon: row.icon, symbol: row.symbol }
                    }
                    if (area.dragged)
                        shelf.w.bringDrag(row.r, area.mapToItem(null, mouse.x, mouse.y))
                }
                onReleased: {
                    if (area.dragged) {
                        shelf.w.bringDrop()
                        shelf.w.dragging = null
                    }
                }
                onCanceled: shelf.w.dragging = null
                onClicked: if (!area.dragged) shelf.activate(row.index)
            }
        }
    }
}
