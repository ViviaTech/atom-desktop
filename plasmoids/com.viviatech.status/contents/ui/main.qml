import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import Atom
import Atom.Native
import Rice

// The status island (it replaces Plasma's system tray): your apps' tray icons (Atom.Native Tray: a click
// brings the app's window back, or opens the app when it has none; a right click its menu on the shell's
// sheet, the middle button its second action, the wheel scrolls it; the quiet ones rest in a stack that
// opens their panel), the room's lights when home (Atom RoomLight: a click opens the Room panel, the middle
// button switches them all, the wheel dims them), then the system's state in glyphs (network, Bluetooth,
// sound, a microphone in use, the battery, Do Not Disturb). A click on the glyphs opens the control
// center (Atom panels/Control.qml).
PlasmoidItem {
    id: root

    RicePalette { id: pal; output: Screen.name }
    readonly property RicePalette screenPal: pal
    BarContext { id: ctx; widget: root }
    readonly property bool upright: ctx.upright             // on a bar at the screen's side: everything under each other
    readonly property real ui: pal.uiScale * ctx.grow       // on the bar...
    function u(n) { return Math.round(n * ui) }
    function pu(n) { return Math.round(n * pal.uiScale) }   // ...and in its panel

    // what a click on the system's glyphs opens: the control center, or its light version (its settings)
    readonly property string systemPanel: Plasmoid.configuration.panel === "quick" ? "quick" : "control"

    // its global shortcut (Meta+V, kept when a bar is converted) opens the clipboard's history where the islands are;
    // Plasma also expands the applet on activation: there's no popup, so it folds straight back
    Connections {
        target: Plasmoid
        function onActivated() {
            if (Shell.kind === "clipboard") { Shell.close("clipboard"); return }
            const scr = Shell.home(Screen.name)
            Shell.open("clipboard", scr, Shell.statusIsland(scr))
        }
    }
    onExpandedChanged: if (expanded) Qt.callLater(() => { root.expanded = false })

    // an app's tray icon: a themed name, or its own picture as a data: URL (Electron apps: Discord, Slack).
    // Kirigami.Icon can't load data: URLs (it shows the "unknown" sheet), so those go to an Image.
    component AppIcon: Item {
        property string iconName: ""
        property string iconSource: ""
        Kirigami.Icon {
            anchors.fill: parent
            visible: parent.iconSource === ""
            source: visible ? parent.iconName : ""
            fallback: News.NOBODY
        }
        Image {
            anchors.fill: parent
            visible: parent.iconSource !== ""
            source: parent.iconSource
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
        }
    }

    // ------------------------------------------------------------------ the notifications' panel
    // On the shell's sheet (Atom panels/Portal.qml makes it there, in this widget's context), grown out of the stack (or a
    // bead: its app's newest message open): Atom's NewsPanel, and at its foot the apps in the stack, one quiet line: a
    // click brings the app's window back (or opens the app), a right click (the pad's X) its menu, the middle button its
    // second action, the wheel scrolls it.
    property Item stack: null                   // the bar's apps (the compact representation's)
    readonly property string myScreenName: root.Window.window ? Screen.name : ""
    readonly property bool appsOpen: Shell.kind === "apps" && Shell.screen === myScreenName
    PortalHost { widget: root; kind: "apps"; screenName: root.myScreenName; popup: root.appsPopup; ownIsland: true }
    // a name to show: the icon's title, else its id made readable ("discord_status_icon_1" -> "Discord")
    function appName(appId, title) {
        if (title && title !== appId) return title
        const id = String(appId || "").replace(/_status_icon(_\d+)?$/i, "").replace(/[-_]+/g, " ").trim()
        return id ? id.charAt(0).toUpperCase() + id.slice(1) : "App"
    }
    function appMenu(row) {
        if (row.hasMenu) Shell.open("traymenu", myScreenName, stack ? stack.island.globalRect() : null, { key: row.key })
        else { Shell.close("apps"); const p = row.mapToGlobal(0, 0); Tray.contextMenu(row.index, p.x, p.y) }
    }
    property Component appsPopup: Component {
        NewsPanel {
            id: ap
            focus: true
            pal: root.screenPal; ui: pal.uiScale
            active: root.appsOpen
            group: root.appsOpen && Shell.args ? (Shell.args.group || "") : ""
            footed: !!root.stack && root.stack.quiet > 0
            Flow {
                id: rowsBox
                width: parent.width
                spacing: root.pu(4)
                readonly property int stopCol: 0
                Repeater {
                    id: rows
                    model: Tray
                    delegate: Rectangle {
                        id: row
                        required property int index
                        required property string key
                        required property string appId
                        required property string title
                        required property string tooltip
                        required property string iconName
                        required property string iconSource
                        required property bool itemIsMenu
                        required property bool hasMenu
                        required property int pid
                        // its icon on the bar: whether it's in the stack, and the names its window goes by
                        readonly property Item twin: root.stack ? root.stack.icons.itemAt(index) : null
                        visible: !!twin && twin.shown && twin.place.stack
                        readonly property string name: root.appName(appId, title)
                        readonly property string detail: {
                            const _ = Windows.tasks.count
                            const w = Windows.stateOf(pid, twin ? twin.names : [])
                            const extra = String(tooltip || "").split("\n").filter(l => l && l.toLowerCase() !== name.toLowerCase())
                            return [w === "minimized" ? "Minimized" : w ? "Open" : "In the tray"].concat(extra).join("  ·  ")
                        }
                        // the panel's keys and pad (Atom Walker)
                        readonly property bool focusStop: visible
                        readonly property string stopKind: "app"
                        readonly property string stopLabel: "app " + appId
                        readonly property int ringGap: 1
                        Accessible.role: Accessible.Button
                        Accessible.name: row.name
                        Accessible.description: row.detail
                        Accessible.onPressAction: activate()
                        function activate() {
                            if (itemIsMenu) { root.appMenu(row); return }
                            if (Shell.debug) console.warn("ATOM apps pick", appId)
                            const p = mapToGlobal(width / 2, height / 2)
                            Shell.close("apps")
                            // the sheet has the focus, so the window comes back (or the app opens)
                            if (!Windows.summon(pid, twin ? twin.names : [])) Tray.activate(index, p.x, p.y)
                        }
                        function menu() { root.appMenu(row) }
                        width: rowLine.implicitWidth + root.pu(20)
                        height: root.pu(34)
                        radius: root.pu(12)
                        color: C.alpha(ap.pal.fg, rowArea.pressed ? 0.1 : rowArea.containsMouse ? 0.07 : 0)
                        Behavior on color { ColorAnimation { duration: Tokens.fast } }
                        PlasmaCore.ToolTipArea {
                            anchors.fill: parent
                            mainText: row.name
                            subText: row.detail
                            MouseArea {
                                id: rowArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                onClicked: mouse => {
                                    const p = mapToGlobal(mouse.x, mouse.y)
                                    if (mouse.button === Qt.MiddleButton) Tray.secondaryActivate(row.index, p.x, p.y)
                                    else if (mouse.button === Qt.RightButton) root.appMenu(row)
                                    else row.activate()
                                }
                                onWheel: wheel => Tray.scroll(row.index, wheel.angleDelta.y || wheel.angleDelta.x, wheel.angleDelta.y === 0)
                            }
                        }
                        Row {
                            id: rowLine
                            anchors.centerIn: parent
                            spacing: root.pu(8)
                            AppIcon {
                                anchors.verticalCenter: parent.verticalCenter
                                width: root.pu(20); height: width
                                iconName: row.iconName
                                iconSource: row.iconSource
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.name
                                color: ap.pal.fgSmall
                                font.family: Tokens.font.ui
                                font.pixelSize: root.pu(13)
                            }
                        }
                    }
                }
            }
        }
    }

    toolTipMainText: (systemPanel === "quick" ? "Quick settings" : "Control Center") + Hotkeys.after("control")
    toolTipSubText: compactRepresentationItem ? compactRepresentationItem.says : ""
    preferredRepresentation: compactRepresentation

    compactRepresentation: GridLayout {
        id: compact
        readonly property string says: sys.says
        flow: root.upright ? GridLayout.TopToBottom : GridLayout.LeftToRight
        columnSpacing: root.upright ? 0 : root.u(4)
        rowSpacing: 0
        // whole pixels: the panel sizes a widget to the floor of a fractional width but keeps the room,
        // and the island's glass then parts at the joint (a hairline of wallpaper)
        Layout.minimumWidth: root.upright ? 0 : Math.ceil(implicitWidth)
        Layout.preferredWidth: root.upright ? -1 : Layout.minimumWidth
        Layout.minimumHeight: root.upright ? Math.ceil(implicitHeight) : 0
        Layout.preferredHeight: root.upright ? Layout.minimumHeight : -1
        Layout.fillHeight: !root.upright
        Layout.fillWidth: root.upright
        function replace() { if (roomBtn.visible) roomBtn.place(); if (stackIsland.visible) stackIsland.place(); sys.place() }
        onWidthChanged: Qt.callLater(compact.replace)
        onHeightChanged: Qt.callLater(compact.replace)

        Item {      // (standing, the glyphs bring half of the room between them along)
            implicitWidth: root.upright ? 0 : root.u(Tokens.space.sm)
            implicitHeight: root.upright ? root.u(Math.max(0, ctx.padStart - 7)) : 0
        }

        // notifications: the apps with news you haven't seen (Atom Notify), stacked exactly as the quiet apps are
        // (resting on each other, one island: the user, 2026-11-15; they used to be beads that fanned out): each
        // app's own icon, nothing around it (the user, 2026-12-22), with how many on its corner. A click opens the
        // notifications panel at the first app's group and clears nothing: they're seen there, or when the
        // app's window gets the focus.
        Item {
            id: beads
            readonly property int n: Notify.unseenOrder.count
            readonly property real slot: root.u(30)
            readonly property real step: root.u(17)      // (wider than the quiet stack's: each count stays readable)
            readonly property real rise: root.u(2)
            property real along: n > 0 ? slot + (n - 1) * step : 0
            Behavior on along { NumberAnimation { duration: apps.glide; easing.type: Tokens.grow } }
            visible: n > 0
            Layout.fillHeight: !root.upright
            Layout.fillWidth: root.upright
            Layout.rightMargin: visible && !root.upright ? root.u(6) : 0
            Layout.bottomMargin: visible && root.upright ? root.u(6) : 0
            Layout.preferredWidth: root.upright ? -1 : along
            Layout.preferredHeight: root.upright ? along : -1
            Rectangle {     // its island lights up under the pointer, and in the accent while the panel is open
                readonly property real thin: root.u(5)
                anchors { fill: parent; topMargin: root.upright ? 0 : thin; bottomMargin: anchors.topMargin; leftMargin: root.upright ? thin : 0; rightMargin: anchors.leftMargin }
                radius: Math.min(width, height) / 2
                color: C.alpha(notesIsland.open ? pal.primary : pal.fg, notesIsland.open ? 0.22 : notesIsland.pressed ? 0.12 : notesIsland.containsMouse ? 0.08 : 0)
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            Repeater {
                id: beadIcons
                model: Notify.unseenOrder
                delegate: Item {
                    id: bead
                    required property string gid
                    required property int index
                    readonly property var app: Notify.info[gid] || null
                    readonly property real ahead: index * beads.step
                    readonly property real aside: ((beads.n - 1) / 2 - index) * beads.rise
                    width: root.upright ? beads.width : beads.slot
                    height: root.upright ? beads.slot : beads.height
                    x: root.upright ? aside : ahead
                    y: root.upright ? ahead : aside
                    z: beads.n - index          // the lowest step in front, as the quiet apps'
                    Behavior on x { NumberAnimation { duration: apps.glide; easing.type: Tokens.grow } }
                    Behavior on y { NumberAnimation { duration: apps.glide; easing.type: Tokens.grow } }
                    AppIcon {
                        id: beadIcon
                        anchors.centerIn: parent
                        width: root.u(22); height: width
                        iconName: bead.app ? bead.app.icon : ""
                        iconSource: ""
                    }
                    Rectangle {     // (a dark edge, so it stands apart from the icons under it)
                        anchors.centerIn: news
                        width: news.width + root.u(3); height: news.height + root.u(3); radius: height / 2
                        color: pal.surfaceLowest
                    }
                    Rectangle {     // how many, on its corner: a dot for one, then the number
                        id: news
                        readonly property int count: bead.app ? bead.app.unread : 0
                        readonly property bool one: count < 2
                        anchors { horizontalCenter: beadIcon.right; verticalCenter: beadIcon.top; horizontalCenterOffset: -root.u(2); verticalCenterOffset: root.u(3) }
                        height: root.u(one ? 8 : 13)
                        width: one ? height : Math.max(height, countText.implicitWidth + root.u(6))
                        radius: height / 2
                        color: pal.primary
                        Text {
                            id: countText
                            anchors.centerIn: parent
                            visible: !parent.one
                            text: parent.count > 9 ? "9+" : parent.count
                            color: pal.primaryInk
                            font.family: Tokens.font.ui
                            font.weight: Font.Bold
                            font.pixelSize: root.u(9.5)
                        }
                    }
                }
            }
            // the stack, as one island over its icons (Plasma's tooltip wraps it: a Qt Quick Controls tooltip
            // would take the pointer from the bar)
            PlasmaCore.ToolTipArea {
                anchors.fill: parent
                z: 1000
                active: !notesIsland.open && !Shell.underCards(beads, root.myScreenName)
                mainText: (beads.n === 1 ? (Notify.unseen[0] ? Notify.unseen[0].name : "") : beads.n + " apps with news") + Hotkeys.after("apps")
                subText: Notify.unseen.map(u => u.name + ": " + u.unread + " new").join("\n")
                Island {
                    id: notesIsland
                    anchors.fill: parent
                    kind: "apps"
                    args: ({ group: Notify.unseen[0] ? Notify.unseen[0].key : "" })
                    name: Notify.unseen.map(u => u.name + ": " + u.unread + " new").join(", ")
                    cursorShape: Qt.PointingHandCursor
                }
            }
        }

        // the apps' icons. One with news (unseen notifications, or asking for you) stands on its own; the
        // quiet ones (open in the background, nothing new) rest on each other in a stack of stairs, one island:
        // a click opens their panel on the shell's sheet, like the control center's. News slides an app out of
        // the stack, and once it's been seen the app steps back in.
        Item {
            id: apps
            property alias icons: appIcons
            property alias island: stackIsland
            readonly property real slot: root.u(root.upright ? 36 : 32)
            readonly property real step: root.u(10)      // how much of a stacked icon shows past the one in front
            readonly property real rise: root.u(2)      // each step stands this much higher
            readonly property int glide: Tokens.ms(380)
            property int quiet: 0                       // icons in the stack
            property int loud: 0                        // icons on their own
            // the island opens the apps' panel, the notifications' home too: a lone quiet app is just an icon
            // unless there's history to reach, and with no quiet app at all a bell stands in for the stack
            readonly property bool history: Notify.any
            readonly property bool stacked: quiet > 1 || (quiet === 1 && history)
            readonly property bool bell: quiet === 0 && history
            // (lengths: along the bar)
            readonly property real stackLength: quiet === 0 ? (bell ? slot : 0) : stacked ? slot + (quiet - 1) * step : slot
            property real shownLength: stackLength + loud * slot
            Behavior on shownLength { NumberAnimation { duration: apps.glide; easing.type: Tokens.grow } }
            visible: quiet + loud > 0 || bell
            Layout.fillHeight: !root.upright
            Layout.fillWidth: root.upright
            Layout.preferredWidth: root.upright ? -1 : visible ? shownLength : 0
            Layout.preferredHeight: !root.upright ? -1 : visible ? shownLength : 0
            // who goes where: the stack first, in the tray's order, then the ones with news
            function relayout() {
                let q = 0, l = 0
                for (let i = 0; i < appIcons.count; i++) {
                    const it = appIcons.itemAt(i)
                    if (!it || !it.shown) continue
                    it.place = it.news ? { stack: false, i: l++ } : { stack: true, i: q++ }
                }
                quiet = q
                loud = l
                if (Shell.debug) { console.warn("ATOM tray stack", q, "alone", l); report.restart() }
            }
            Component.onCompleted: { root.stack = apps; Qt.callLater(relayout) }
            Timer {     // tests (Shell.debug): where each icon ends up once it has glided there
                id: report
                interval: apps.glide + 80
                onTriggered: {
                    for (let i = 0; i < appIcons.count; i++) {
                        const it = appIcons.itemAt(i)
                        if (!it || !it.shown) continue
                        const p = it.mapToGlobal(it.width / 2, it.height / 2)
                        console.warn("ATOM tray at", it.appId, Math.round(p.x), Math.round(p.y), it.place.stack ? "stack" : "alone")
                    }
                    if (stackIsland.visible) {
                        const c = stackIsland.mapToGlobal(stackIsland.width / 2, stackIsland.height / 2)
                        console.warn("ATOM tray island", Math.round(c.x), Math.round(c.y))
                    }
                }
            }

            Rectangle {     // the stack's island lights up under the pointer, and in the accent while its panel is open
                readonly property real thin: root.u(5)
                x: root.upright ? thin : 0
                y: root.upright ? 0 : thin
                width: root.upright ? parent.width - 2 * thin : apps.stackLength
                height: root.upright ? apps.stackLength : parent.height - 2 * thin
                visible: stackIsland.visible
                radius: Math.min(width, height) / 2
                color: C.alpha(stackIsland.open ? pal.primary : pal.fg, stackIsland.open ? 0.22 : stackIsland.pressed ? 0.12 : stackIsland.containsMouse ? 0.08 : 0)
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }

            Repeater {
                id: appIcons
                model: Tray
                onItemAdded: Qt.callLater(apps.relayout)
                onItemRemoved: Qt.callLater(apps.relayout)
                // Plasma's tooltip wraps the icon's MouseArea (Qt Quick Controls' tooltips open as popup windows
                // that take the pointer from the bar: the next click only closed the tooltip)
                delegate: PlasmaCore.ToolTipArea {
                    id: app
                    required property int index
                    required property string key
                    required property string appId
                    required property string title
                    required property string status
                    required property string iconName
                    required property string iconSource
                    required property string tooltip
                    required property bool itemIsMenu
                    required property bool hasMenu
                    required property int pid
                    readonly property bool shown: status !== "Passive"
                    // the names it may go by: its tray id ("discord_status_icon_1" -> "discord"), its title, its window's app id
                    readonly property var names: {
                        const _ = Windows.tasks.count
                        const n = [String(appId).replace(/_status_icon(_\d+)?$/i, ""), title]
                        const w = Windows.appIdOf(pid, n)
                        if (w) n.push(w)
                        return n
                    }
                    readonly property bool news: status === "NeedsAttention" || Notify.unreadFor(names) > 0
                    onShownChanged: Qt.callLater(apps.relayout)
                    onNewsChanged: Qt.callLater(apps.relayout)
                    property var place: ({ stack: true, i: 0 })
                    readonly property bool inStack: place.stack && apps.stacked     // drawn only: the island takes the pointer
                    visible: shown
                    readonly property real ahead: !place.stack ? apps.stackLength + place.i * apps.slot : inStack ? place.i * apps.step : 0
                    readonly property real aside: inStack ? ((apps.quiet - 1) / 2 - place.i) * apps.rise : 0
                    width: root.upright ? apps.width : apps.slot
                    height: root.upright ? apps.slot : apps.height
                    x: root.upright ? aside : ahead
                    y: root.upright ? ahead : aside
                    z: place.stack ? apps.quiet - place.i : 0      // the lowest step in front
                    Behavior on x { NumberAnimation { duration: apps.glide; easing.type: Tokens.grow } }
                    Behavior on y { NumberAnimation { duration: apps.glide; easing.type: Tokens.grow } }
                    readonly property var lines: String(tooltip || title).split("\n")
                    active: !Shell.underCards(app, root.myScreenName)
                    mainText: inStack ? "" : lines[0]
                    subText: inStack ? "" : lines.slice(1).join("\n")
                    Accessible.role: Accessible.Button
                    Accessible.name: lines[0]
                    Accessible.ignored: inStack
                    Accessible.onPressAction: area.press(Qt.LeftButton, area.width / 2, area.height / 2)
                    Rectangle {
                        anchors.centerIn: parent
                        width: root.u(31); height: width; radius: width / 2
                        color: C.alpha(pal.fg, app.inStack ? 0 : area.pressed ? 0.16 : area.containsMouse ? 0.1 : 0)
                        Behavior on color { ColorAnimation { duration: Tokens.fast } }
                    }
                    AppIcon {
                        anchors.centerIn: parent
                        width: root.u(22); height: width
                        iconName: app.iconName
                        iconSource: app.iconSource
                        scale: area.pressed ? 0.9 : 1
                        Behavior on scale { NumberAnimation { duration: Tokens.fast } }
                    }
                    Rectangle {     // it wants you
                        visible: app.status === "NeedsAttention"
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: root.u(4) }
                        width: root.u(5); height: width; radius: width / 2
                        color: pal.primary
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        enabled: !app.inStack
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        function globalRect() { return Shell.rectOf(area, 0, 0, width, height) }
                        onClicked: mouse => press(mouse.button, mouse.x, mouse.y)
                        function press(button, x, y) {
                            if (Shell.debug) console.warn("ATOM tray click", app.appId, button, "window", Windows.windowOf(app.pid, app.names))
                            const p = mapToGlobal(x, y)
                            if (button === Qt.MiddleButton) Tray.secondaryActivate(app.index, p.x, p.y)
                            else if (button === Qt.RightButton || app.itemIsMenu) {
                                if (app.hasMenu) Shell.toggle("traymenu", Screen.name, globalRect(), { key: app.key })
                                else Tray.contextMenu(app.index, p.x, p.y)
                            }
                            // its window comes back (or goes down when it has the focus); with none, the app opens one
                            else if (!Windows.summon(app.pid, app.names)) Tray.activate(app.index, p.x, p.y)
                        }
                        onWheel: wheel => Tray.scroll(app.index, wheel.angleDelta.y || wheel.angleDelta.x, wheel.angleDelta.y === 0)
                    }
                }
            }

            Text {      // no quiet app, only the notifications' history: the bell is the island
                visible: apps.bell
                width: root.upright ? apps.width : apps.slot
                height: root.upright ? apps.slot : apps.height
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: "notifications"
                color: stackIsland.open ? pal.primary : pal.fg
                font.family: Tokens.font.icons
                font.pixelSize: root.u(22)
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            // the stack, as one island over its icons: a click opens the notifications' panel (root.appsPopup)
            PlasmaCore.ToolTipArea {
                visible: apps.stacked || apps.bell
                z: 1000
                width: root.upright ? apps.width : apps.stackLength
                height: root.upright ? apps.stackLength : apps.height
                active: !stackIsland.open && !Shell.underCards(apps, root.myScreenName)
                mainText: (apps.history ? "Notifications" : "In the background") + Hotkeys.after("apps")
                subText: Notify.jobs.count > 0 ? Notify.jobs.count === 1 ? "A copy or another task is running" : Notify.jobs.count + " tasks" : ""
                Island {
                    id: stackIsland
                    anchors.fill: parent
                    kind: "apps"
                    name: apps.history ? "Notifications" : "In the background"
                    cursorShape: Qt.PointingHandCursor
                }
            }
        }
        // smart room lighting (Atom RoomLight connector), shown only when local drivers answer: lit while any is on
        // (and not here while this screen's bar has a button of its own for it: com.viviatech.button)
        Island {
            id: roomBtn
            kind: "room"
            name: RoomLight.roomTitle
            visible: RoomLight.present && !Shell.taken("room", root.myScreenName)
            Layout.preferredWidth: root.upright ? -1 : root.u(32)
            Layout.preferredHeight: root.upright ? root.u(36) : -1
            Layout.fillHeight: !root.upright
            Layout.fillWidth: root.upright
            cursorShape: Qt.PointingHandCursor
            property real wheelRest: 0
            onWheel: wheel => {
                wheelRest += wheel.angleDelta.y                 // a notch is 120; touchpads send many small ones
                const notches = Math.trunc(wheelRest / 120)
                if (notches === 0) return
                wheelRest -= notches * 120
                RoomLight.nudge(notches * 5)
            }
            Rectangle {
                anchors.centerIn: parent
                width: root.u(31); height: width; radius: width / 2
                color: C.alpha(roomBtn.open ? pal.primary : pal.fg, roomBtn.open ? 0.22 : roomBtn.pressed ? 0.16 : roomBtn.containsMouse ? 0.1 : 0)
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            Text {
                anchors.centerIn: parent
                text: "lightbulb"
                color: roomBtn.open ? pal.primary : RoomLight.anyOn ? pal.fg : pal.muted
                font.family: Tokens.font.icons
                font.pixelSize: root.u(22)
                scale: roomBtn.pressed ? 0.9 : 1
                Behavior on scale { NumberAnimation { duration: Tokens.fast } }
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            MouseArea {         // the middle button: every light on or off (left clicks fall through to the island)
                anchors.fill: parent
                acceptedButtons: Qt.MiddleButton
                onClicked: RoomLight.setAll(!RoomLight.anyOn)
            }
            PlasmaCore.ToolTipArea {
                anchors.fill: parent
                active: !roomBtn.open && !Shell.underCards(roomBtn, root.myScreenName)
                mainText: RoomLight.roomTitle
                subText: RoomLight.summary + "\nMiddle-click: all on or off  ·  wheel: dim"
            }
        }
        Rectangle {     // between the apps and the system
            visible: !root.upright && (Tray.count > 0 || roomBtn.visible)
            Layout.preferredWidth: 1
            Layout.preferredHeight: root.u(16)
            Layout.leftMargin: root.u(4)
            Layout.rightMargin: root.u(2)
            color: C.alpha(pal.fg, 0.18)
        }

        // the system: one island, opens the control center (or its light version)
        SystemIsland {
            id: sys
            ricePalette: pal
            ui: root.ui
            upright: root.upright
            kind: root.systemPanel
            name: "Control Center, " + says.replace(/  ·  /g, ", ")
            Layout.fillHeight: !root.upright
            Layout.fillWidth: root.upright
            Layout.preferredWidth: root.upright ? -1 : implicitWidth
            Layout.preferredHeight: root.upright ? implicitHeight : -1
        }
        Item {
            implicitWidth: root.upright ? 0 : root.u(Tokens.space.xs)
            implicitHeight: root.upright ? root.u(Math.max(0, ctx.padEnd - 7)) : 0
        }
    }
    // never shown (the panels are the shell's), but a panel applet draws nothing without one
    fullRepresentation: Item {}
}
