import QtQuick
import QtQuick.Layouts
import Rice
import "../parts"
import "order.js" as Order

// Arranging the control center's switches: a plain list. A press shows or hides one; dragging its handle moves it. With the keys
// or a controller: Enter shows or hides, the Menu key (X) picks one up, Up and Down then move it, Enter puts it down.
ColumnLayout {
    id: ar
    required property RicePalette pal
    property real ui: 1
    property var items: []                  // [{ id, icon, label, note, shown, fixed }] in their order
    property Item grabbed: null             // (the one picked up with the keys: Walker.qml)
    property bool keyed: false
    signal order(var ids)
    signal show(string id, bool on)
    signal reset()
    function u(n) { return Math.round(n * ui) }
    spacing: u(6)
    readonly property var ids: items.filter(i => !i.fixed).map(i => i.id)
    property string dragging: ""
    // the rows, moved in place: a row being dragged stays the same one
    ListModel { id: rows }
    onItemsChanged: {
        for (let i = 0; i < items.length; i++) {
            let j = -1
            for (let k = i; k < rows.count; k++) if (rows.get(k).sid === items[i].id) { j = k; break }
            if (j < 0) rows.insert(i, { sid: items[i].id })
            else if (j !== i) rows.move(j, i, 1)
        }
        while (rows.count > items.length) rows.remove(rows.count - 1)
    }

    Text {
        Layout.fillWidth: true
        Layout.leftMargin: ar.u(4); Layout.bottomMargin: ar.u(2)
        text: ar.keyed ? "Enter shows or hides one · Menu (X) picks it up to move it" : "Press one to show or hide it, drag its handle to move it"
        wrapMode: Text.Wrap
        color: ar.pal.fgSmall
        font.family: Tokens.font.ui
        font.pixelSize: ar.u(11)
    }
    Repeater {
        model: rows
        delegate: Rectangle {
            id: r
            required property string sid
            readonly property var it: ar.items.find(i => i.id === sid) || ({ id: "", icon: "", label: "", note: "", shown: false, fixed: true })
            readonly property bool up: ar.grabbed === r || ar.dragging === sid
            // the panel's keys: Enter shows or hides, the Menu key picks it up, and then stepBy moves it
            readonly property bool focusStop: visible
            readonly property string stopKind: "mover"
            readonly property string stopLabel: it.label
            readonly property bool holds: !it.fixed
            function activate() { ar.show(sid, !it.shown) }
            Accessible.role: Accessible.CheckBox
            Accessible.name: it.label
            Accessible.description: it.note
            Accessible.checked: it.shown
            Accessible.onPressAction: activate()
            Accessible.onToggleAction: activate()
            function stepBy(dir) { ar.order(Order.move(ar.ids, sid, -dir)) }
            Layout.fillWidth: true
            implicitHeight: ar.u(44)
            radius: ar.u(14)
            color: C.alpha(ar.pal.fg, up ? 0.14 : rm.containsMouse ? 0.08 : 0.045)
            border.width: up ? ar.u(2) : 0
            border.color: ar.pal.primary
            Behavior on color { ColorAnimation { duration: Tokens.fast } }
            MouseArea { id: rm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: r.activate() }
            Text {
                id: grip
                x: ar.u(10)
                anchors.verticalCenter: parent.verticalCenter
                visible: !r.it.fixed
                text: "drag_indicator"
                color: gm.containsMouse || r.up ? ar.pal.fg : ar.pal.fgDim
                font.family: Tokens.font.icons
                font.pixelSize: ar.u(18)
                MouseArea {
                    id: gm
                    anchors.fill: parent
                    anchors.margins: -ar.u(10)
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: ar.dragging = r.sid
                    // past the middle of a neighbour: they change places
                    onPositionChanged: mouse => {
                        if (!pressed) return
                        const by = Math.round((mapToItem(r, 0, mouse.y).y - r.height / 2) / (r.height + ar.spacing))
                        if (by !== 0) ar.order(Order.move(ar.ids, r.sid, by))
                    }
                    onReleased: ar.dragging = ""
                    onCanceled: ar.dragging = ""
                }
            }
            Text {
                id: ic
                x: ar.u(38)
                anchors.verticalCenter: parent.verticalCenter
                text: r.it.icon
                color: r.it.shown ? ar.pal.fg : ar.pal.fgDim
                font.family: Tokens.font.icons
                font.pixelSize: ar.u(20)
            }
            Row {
                anchors { left: ic.right; leftMargin: ar.u(12); right: sw.left; rightMargin: ar.u(10); verticalCenter: parent.verticalCenter }
                spacing: ar.u(8)
                Text { id: nm; anchors.verticalCenter: parent.verticalCenter; text: r.it.label; color: r.it.shown ? ar.pal.fg : ar.pal.fgDim; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: ar.u(13) }
                Text { anchors.verticalCenter: parent.verticalCenter; width: Math.max(0, parent.width - nm.width - parent.spacing); text: r.it.note; elide: Text.ElideRight; color: ar.pal.fgSmall; font.family: Tokens.font.ui; font.pixelSize: ar.u(11) }
            }
            Toggle { id: sw; anchors { right: parent.right; rightMargin: ar.u(12); verticalCenter: parent.verticalCenter } pal: ar.pal; ui: ar.ui; on: r.it.shown }
        }
    }
    Push {
        Layout.alignment: Qt.AlignRight
        Layout.topMargin: ar.u(4)
        pal: ar.pal; ui: ar.ui
        text: "Reset"
        icon: "restart_alt"
        onClicked: ar.reset()
    }
}
