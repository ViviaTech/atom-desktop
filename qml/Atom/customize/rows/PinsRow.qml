pragma ComponentBehavior: Bound
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import Atom
import Rice
import ".."
import "../../panels/parts"

// The apps pinned on the taskbar, as they stand there: one is dragged to its place, pressed for what can be done with it, and unpinned by
// its cross; the last tile pins another. `with`: the widget they're on (com.viviatech.glimpse), which keeps them; what it draws of them is read off it.
SettingRow {
    id: row
    readonly property var bar: row.c.arrangement.bar
    readonly property Item widget: { const b = row.bar, s = b ? b.slots[row.spec.with] : null; return s ? s.appletItem : null }
    readonly property var kept: row.widget ? Array.from(row.widget.cfg.launchers) : []
    // [{ key: its launcher's url, name, icon }], in their order
    readonly property var pins: {
        const w = row.widget, l = w ? w.launchers : null, R = TaskManager.AbstractTasksModel, out = []
        void row.kept.length; void told.n
        for (let i = 0; l && i < l.count; i++) {
            const at = l.index(i, 0), key = String(l.data(at, R.LauncherUrlWithoutIcon))
            if (l.data(at, R.IsLauncher) !== true) continue         // (an open app that isn't pinned)
            out.push({ key: row.kept.find(k => k === key || k.split("?")[0] === key) || key, name: String(l.data(at, R.AppName) || l.data(at, Qt.DisplayRole) || ""), icon: l.data(at, Qt.DecorationRole) })
        }
        return out
    }
    QtObject { id: told; property int n: 0 }
    Connections { target: row.widget ? row.widget.launchers : null; function onDataChanged() { told.n++ } function onRowsMoved() { told.n++ } }
    // in the order of `keys` (what's kept but isn't on this computer any more stays, at the end)
    function keep(keys) { row.host.run("pins", [row.spec.with, keys.concat(row.kept.filter(k => !row.pins.some(p => p.key === k)))]) }
    function put(key, to) {
        const keys = row.pins.map(p => p.key), i = keys.indexOf(key), n = Math.max(0, Math.min(keys.length - 1, to))
        if (i < 0 || n === i) return
        keys.splice(i, 1); keys.splice(n, 0, key)
        row.keep(keys)
    }
    function unpin(key) { row.keep(row.pins.map(p => p.key).filter(k => k !== key)) }
    usual: true
    onPinsChanged: tiles.sync(row.pins.map(p => p.key))
    Component.onCompleted: tiles.sync(row.pins.map(p => p.key))
    KeyedList { id: tiles }
    Item {
        id: grid
        readonly property int across: 8
        readonly property real gap: row.ui.d(6)
        readonly property real one: Math.floor((row.width - (across - 1) * gap) / across)
        property string held: ""                // the one in hand, and the place it's over
        property int over: -1
        y: head.height
        width: row.width; height: Math.ceil((row.pins.length + 1) / across) * (one + gap) - gap
        function xAt(i) { return Math.max(0, i) % grid.across * (grid.one + grid.gap) }
        function yAt(i) { return Math.floor(Math.max(0, i) / grid.across) * (grid.one + grid.gap) }
        function placeAt(x, y) { return Math.max(0, Math.min(row.pins.length - 1, Math.max(0, Math.min(across - 1, Math.floor(x / (one + gap)))) + across * Math.max(0, Math.floor(y / (one + gap))))) }
        Repeater {
            model: tiles
            Press {
                id: one
                required property string key
                readonly property var q: row.pins.find(p => p.key === one.key) || ({ name: "", icon: "" })
                readonly property int place: row.pins.indexOf(one.q)
                // (the others make room for the one in hand)
                readonly property int shown: { const from = row.pins.findIndex(p => p.key === grid.held); return from < 0 || one.key === grid.held ? one.place : one.place > from && one.place <= grid.over ? one.place - 1 : one.place < from && one.place >= grid.over ? one.place + 1 : one.place }
                readonly property bool mine: grid.held === one.key
                property point from: Qt.point(0, 0)         // (in hand: where it stood, where it was taken, where it is)
                property point taken: Qt.point(0, 0)
                property point spot: Qt.point(0, 0)
                drags: true
                onLifted: at => { one.from = Qt.point(one.x, one.y); one.spot = one.from; one.taken = at; grid.over = one.place; grid.held = one.key }
                onMoved: at => { one.spot = Qt.point(one.from.x + at.x - one.taken.x, one.from.y + at.y - one.taken.y); grid.over = grid.placeAt(one.spot.x + one.width / 2, one.spot.y + one.height / 2) }
                onDropped: { const to = grid.over; one.kept(); row.put(one.key, to) }
                onKept: { grid.held = ""; grid.over = -1 }
                ui: row.ui
                width: grid.one; height: grid.one
                radius: row.ui.d(15)
                x: one.mine ? one.spot.x : grid.xAt(one.shown)
                y: one.mine ? one.spot.y : grid.yAt(one.shown)
                z: one.mine ? 2 : 0
                scale: one.mine ? 1.08 : 1
                Behavior on x { enabled: !one.mine; NumberAnimation { duration: row.ui.ms(260); easing.type: Easing.OutCubic } }
                Behavior on y { enabled: !one.mine; NumberAnimation { duration: row.ui.ms(260); easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: Tokens.base } }
                label: q.name
                line: q.name + ". Drag it to its place, or press it for more."
                menus: false
                onPressed: one.more()
                onAsked: one.more()
                function more() {
                    row.host.menu({ from: one, name: one.q.name, items: [one.place > 0 && { name: "One place earlier", icon: "arrow_back", act: () => row.put(one.key, one.place - 1) },
                        one.place < row.pins.length - 1 && { name: "One place later", icon: "arrow_forward", act: () => row.put(one.key, one.place + 1) }, { name: "Unpin", icon: "keep_off", act: () => row.unpin(one.key) }].filter(a => a) })
                }
                Rectangle { anchors.fill: parent; radius: one.radius; color: one.lit || one.mine ? row.ui.g3 : row.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                Kirigami.Icon { anchors.centerIn: parent; width: Math.round(parent.width * 0.66); height: width; source: one.q.icon || "application-x-executable" }
                Rectangle {     // its cross
                    visible: one.hovered || cross.containsMouse
                    anchors { right: parent.right; top: parent.top; margins: row.ui.d(-3) }
                    width: row.ui.d(20); height: width; radius: width / 2
                    color: cross.containsMouse ? row.ui.pal.bad : C.mix(row.ui.pal.surfaceLowest, row.ui.ink, 0.2)
                    Sym { anchors.centerIn: parent; ui: row.ui; size: 14; text: "close" }
                    MouseArea { id: cross; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: row.unpin(one.key) }
                }
            }
        }
        Press {
            id: add
            ui: row.ui
            width: grid.one; height: grid.one
            x: grid.xAt(row.pins.length); y: grid.yAt(row.pins.length)
            radius: row.ui.d(15)
            on: adding.open
            label: "Pin another app"; line: "Any app there is."
            onPressed: adding.open = !adding.open
            Rectangle { anchors.fill: parent; radius: add.radius; color: add.lit || adding.open ? row.ui.g2 : "transparent"; border { width: 1; color: row.ui.g3 } }
            Sym { anchors.centerIn: parent; ui: row.ui; size: 24; text: "add"; rotation: adding.open ? 45 : 0; Behavior on rotation { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } } }
        }
    }
    // every app there is, as the launcher has them
    Column {
        id: adding
        property bool open: false
        property string sought: ""
        readonly property var all: {
            const host = adding.open ? Shell.launcherHost : null, by = host && host.homeModel ? host.homeModel.byCat : null
            return ((by && by.all) || []).filter(a => a.url.indexOf(".desktop") > 0).map(a => ({ name: a.name, icon: a.icon, url: row.widget ? row.widget.launcherUrlFor(a.url) : a.url })).filter(a => !row.kept.some(k => k === a.url))
        }
        readonly property var found: { const w = adding.sought.trim().toLowerCase(); return w ? adding.all.filter(a => a.name.toLowerCase().indexOf(w) >= 0) : adding.all }
        onOpenChanged: if (open) Qt.callLater(find.activate); else { find.text = ""; adding.sought = "" }
        y: grid.y + grid.height + row.ui.d(8)
        visible: open
        width: row.width
        spacing: row.ui.d(8)
        Field {
            id: find
            visible: adding.open
            width: parent.width
            pal: row.ui.pal; ui: row.ui.k * 1.1
            placeholder: adding.all.length ? "Find one of " + adding.all.length : "The launcher has them: put it on the taskbar first"
            onEdited: adding.sought = text
            onEntered: if (adding.found.length) adding.pin(adding.found[0])
            onCancelled: { if (text) { text = ""; adding.sought = "" } else adding.open = false }
        }
        function pin(a) { adding.open = false; row.keep(row.pins.map(p => p.key).concat([a.url])) }
        ListView {
            id: list
            width: parent.width; height: Math.min(contentHeight, row.ui.d(288))
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: adding.open ? adding.found : []
            spacing: row.ui.d(3)
            delegate: Press {
                id: app
                required property var modelData
                ui: row.ui
                width: list.width; height: row.ui.d(44)
                radius: row.ui.d(13)
                ringGap: 0
                label: modelData.name; line: "Pin " + modelData.name + "."
                onPressed: adding.pin(modelData)
                Rectangle { anchors.fill: parent; radius: app.radius; color: app.lit ? row.ui.g2 : "transparent" }
                Kirigami.Icon { id: sign; anchors { left: parent.left; leftMargin: row.ui.d(10); verticalCenter: parent.verticalCenter } width: row.ui.d(26); height: width; source: app.modelData.icon }
                Label { anchors { left: sign.right; leftMargin: row.ui.d(12); right: parent.right; rightMargin: row.ui.d(10); verticalCenter: parent.verticalCenter } ui: row.ui; text: app.modelData.name }
            }
        }
    }
    RowHead { id: head; row: row; now: row.pins.length ? row.pins.length + " apps" : "None" }
}
