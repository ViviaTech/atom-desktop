import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasmoid
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import Atom
import Rice

// The bar part of Glimpse: pinned launchers (PinTile), lit when their app runs anywhere.
// On a bar too wide for its screen (Rice/BarFit.qml, step 3) the pins give way: as many as fit stay,
// the rest fold into a folder tile (a 2x2 peek at its apps) that opens them in a popup. The panel
// hands this widget whatever room is left, so it folds exactly as far as it has to, live.
// On a bar at the screen's side they stand under each other, their marks on the side of the screen's edge.
// A panel representation: nothing in here may loop smoothly.
Item {
    id: bar
    property var g                          // the Glimpse root
    // the icons fill the island (the bar gives this widget its whole height: CanFillArea). App icons carry
    // ~15% of empty margin inside their box, so a box of ~78% of the height shows a glyph of ~55%, and the
    // pins sit close: their own margins already part them. Their size comes from the FREE look's island height (the
    // bar's height less its top padding, atom/panel.py BAR_PAD: 6 above, 2 past the bottom): docked, the padding
    // goes and the island grows to the floor's top, and the pins only re-centre in it instead of growing. An Atom
    // bar says that height itself (Rice BarContext.restReach)
    readonly property BarContext ctx: bar.g.fit.context
    readonly property bool upright: ctx.upright
    readonly property real freeH: ctx.restReach > 0 ? ctx.restReach
                                  : Window.window ? (upright ? Math.min(width, Window.window.width - 4) : Math.min(height, Window.window.height - 4)) : (upright ? width : height)
    readonly property int fullSize: Math.max(16, Math.min(Math.round(Kirigami.Units.iconSizes.medium * g.uiScale * ctx.grow * 1.6), Math.round(freeH * 0.78)))
    // a pin's room along the bar
    readonly property real apart: upright ? 1.16 : 1.08
    readonly property int fullW: fullSize + Math.round(fullSize * (apart - 1))
    // short of room they fold, or (taskbar.pins.fold off) all of them get as small as it takes
    readonly property bool folds: Prefs.get("taskbar.pins.fold", bar.g.pal)
    readonly property int leastW: Math.round(fullW * 0.55)
    readonly property int pinW: folds || !folding || count < 1 ? fullW : Math.max(leastW, Math.min(fullW, Math.floor(((upright ? height : width) - 2 * ends + 1) / count) - 1))
    readonly property int iconSize: pinW === fullW ? fullSize : Math.floor(pinW / apart)
    readonly property real ends: upright ? Math.round(5 * g.uiScale * ctx.grow) : 0     // (before the first and after the last)
    readonly property int count: g.launchers.count
    // the screen's edge the bar stands on, "" when it lies along the top or the bottom
    readonly property string side: !upright ? "" : Plasmoid.location === PlasmaCore.Types.RightEdge ? "right" : "left"
    // every pin, 1 px apart; folded as far as it goes: one pin and the folder
    readonly property real natural: count > 0 ? count * (fullW + 1) - 1 + 2 * ends : 0
    readonly property real tightest: !folds && count > 0 ? count * (leastW + 1) - 1 + 2 * ends : count > 2 ? 2 * fullW + 1 + 2 * ends : natural
    // what this widget takes at each fit step (g.riceFit, for BarFit)
    readonly property var fitWidths: [natural, natural, natural, tightest]
    // pins fold only from step 3: until then the numbers on the right go first
    readonly property bool folding: g.fit.step >= 3
    Layout.fillHeight: !upright
    Layout.fillWidth: upright
    // whole pixels: the panel sizes a widget to the floor of a fractional width but keeps the room,
    // and the island's glass then parts at the joint (a hairline of wallpaper)
    Layout.minimumWidth: upright ? 0 : Math.ceil(folding ? tightest : natural)
    Layout.preferredWidth: upright ? -1 : Math.ceil(natural)
    Layout.maximumWidth: upright ? Infinity : Math.ceil(natural)
    Layout.minimumHeight: upright ? Math.ceil(folding ? tightest : natural) : 0
    Layout.preferredHeight: upright ? Math.ceil(natural) : -1
    Layout.maximumHeight: upright ? Math.ceil(natural) : Infinity

    // how many pins the room holds: all, or as many as fit beside the folder (which takes 2 at least)
    readonly property int shown: {
        const room = upright ? height : width
        if (!folds || !folding || count <= 2 || room >= natural - 0.5) return count
        const slots = Math.floor((room - 2 * ends + 1) / (pinW + 1))
        return Math.max(1, Math.min(count - 2, slots - 1))
    }
    readonly property int foldedCount: count - shown
    onFoldedCountChanged: if (foldedCount === 0) folderOpen = false

    // anything running (or asking for attention) in the folder, for its dot
    readonly property var foldedState: {
        const R = TaskManager.AbstractTasksModel
        let running = false, attention = false
        for (let i = shown; i < count; i++) {
            const idx = g.launchers.index(i, 0)
            const info = g.infoFor(g.launchers.data(idx, R.AppId), g.launchers.data(idx, R.LauncherUrlWithoutIcon), g.running)
            if (info && info.count > 0) running = true
            if (info && info.attention) attention = true
        }
        return { running: running, attention: attention }
    }
    function foldedNames() {
        const R = TaskManager.AbstractTasksModel
        const out = []
        for (let i = shown; i < count; i++) {
            const idx = g.launchers.index(i, 0)
            out.push(g.launchers.data(idx, R.AppName) || g.launchers.data(idx, Qt.DisplayRole) || "")
        }
        return out.filter(n => n).join(" · ")
    }

    // (tests: which icons there are, and where)
    Timer {
        running: Shell.debug; interval: 400; repeat: true
        property string last: ""
        onTriggered: {
            const all = Array.from(launcherRow.children).filter(c => c.pinned !== undefined && c.visible).map(c => { const p = c.mapToGlobal(c.width / 2, c.height / 2); return { name: c.model.AppName || c.model.display || "", pinned: c.pinned, windows: c.count, x: Math.round(p.x), y: Math.round(p.y) } })
            const now = JSON.stringify(all)
            if (now !== last) { last = now; console.warn("ATOM app icons", bar.g.screenName, now) }
        }
    }

    DropArea {
        anchors.fill: parent
        onEntered: drag => { drag.accepted = drag.hasUrls && drag.urls.some(u => String(u).endsWith(".desktop")) }
        onDropped: drop => {
            for (const u of drop.urls)
                if (String(u).endsWith(".desktop")) bar.g.addLauncher(bar.g.launcherUrlFor(u))
            drop.acceptProposedAction()
        }
    }
    Grid {
        id: launcherRow
        columns: bar.upright ? 1 : bar.count + 1        // (one number: with rows too, there's a moment between the two when they don't fit)
        y: bar.upright ? Math.max(bar.ends, Math.round((bar.height - height) / 2)) : 0     // (folded: a little room is left over)
        spacing: 1
        Repeater {
            model: bar.g.launchers
            delegate: PinTile {
                g: bar.g
                iconSize: bar.iconSize
                side: bar.side
                width: bar.upright ? bar.width : bar.pinW
                height: bar.upright ? bar.pinW : bar.height
                visible: index < bar.shown
            }
        }

        // the folder: the pins that don't fit, as a 2x2 peek; a click opens them all
        Item {
            id: folder
            visible: bar.foldedCount > 0
            Accessible.role: Accessible.Button
            Accessible.name: i18np("1 more pinned app", "%1 more pinned apps", bar.foldedCount)
            Accessible.description: bar.foldedCount > 0 ? bar.foldedNames() : ""
            Accessible.onPressAction: bar.folderOpen = !bar.folderOpen
            width: bar.upright ? bar.width : bar.pinW
            height: bar.upright ? bar.pinW : bar.height

            Rectangle {     // hover, as on a pin
                anchors.centerIn: parent
                width: bar.iconSize + 8
                height: width
                radius: Tokens.radius.sm
                color: C.alpha(bar.g.cFg, fma.pressed ? Tokens.alpha.press : fma.containsMouse || bar.folderOpen ? Tokens.alpha.hover : 0)
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
            Rectangle {     // the folder itself: a pane of the bar's glass
                id: pane
                anchors.centerIn: parent
                width: bar.iconSize
                height: width
                radius: Tokens.radius.sm
                color: C.alpha(bar.g.cFg, 0.08)
                border.width: 1
                border.color: C.alpha(bar.g.cFg, fma.containsMouse || bar.folderOpen ? 0.30 : 0.16)
                Behavior on border.color { ColorAnimation { duration: Tokens.fast } }
                scale: fma.pressed ? 0.92 : fma.containsMouse ? 1.06 : 1
                Behavior on scale { NumberAnimation { duration: Tokens.fast; easing.type: Tokens.enter } }

                Grid {
                    id: peek
                    anchors.centerIn: parent
                    columns: 2
                    readonly property real gap: Math.max(2, Math.round(bar.iconSize / 14))
                    spacing: gap
                    readonly property real cell: Math.floor((pane.width - 3 * gap) / 2)
                    Repeater {
                        model: bar.g.launchers
                        delegate: Kirigami.Icon {
                            required property int index
                            required property var model
                            visible: index >= bar.shown && index < bar.shown + 4
                            width: peek.cell
                            height: width
                            source: model.decoration
                        }
                    }
                }
            }
            Rectangle {     // something in the folder runs: one dot (red: it wants attention)
                visible: bar.foldedState.running || bar.foldedState.attention
                x: bar.side === "left" ? 2 : bar.side === "right" ? parent.width - width - 2 : (parent.width - width) / 2
                y: bar.side ? (parent.height - height) / 2 : parent.height - height - 2
                width: 4; height: 4; radius: 2
                color: bar.foldedState.attention ? bar.g.cRed : C.alpha(bar.g.cFg, 0.75)
            }

            PlasmaCore.ToolTipArea {
                anchors.fill: parent
                active: !bar.folderOpen
                mainText: i18np("1 more pinned app", "%1 more pinned apps", bar.foldedCount)
                subText: bar.foldedCount > 0 ? bar.foldedNames() : ""
                MouseArea {
                    id: fma
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        // a click on the folder while it's open closes it (the popup loses focus first,
                        // then this click would open it again)
                        if (!bar.folderOpen && Date.now() - bar.closedAt < 300) return
                        bar.folderOpen = !bar.folderOpen
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ the open folder
    property bool folderOpen: false
    property real closedAt: 0
    property int menusOpen: 0               // a pin's context menu open in the folder
    onFolderOpenChanged: if (!folderOpen) { closedAt = Date.now(); menusOpen = 0 }
    Loader {
        active: bar.folderOpen
        sourceComponent: PlasmaCore.PopupPlasmaWindow {
            id: win
            visualParent: folder
            popupDirection: bar.side === "left" ? Qt.RightEdge : bar.side === "right" ? Qt.LeftEdge
                            : Plasmoid.location === PlasmaCore.Types.TopEdge ? Qt.BottomEdge : Qt.TopEdge
            animated: true
            removeBorderStrategy: Plasmoid.location === PlasmaCore.Types.Floating
                ? PlasmaCore.AppletPopup.AtScreenEdges
                : PlasmaCore.AppletPopup.AtScreenEdges | PlasmaCore.AppletPopup.AtPanelEdges
            margin: (Plasmoid.containmentDisplayHints & PlasmaCore.Types.ContainmentPrefersFloatingApplets) ? Kirigami.Units.largeSpacing : 0
            width: pins.implicitWidth + leftPadding + rightPadding
            height: pins.implicitHeight + topPadding + bottomPadding

            mainItem: Row {
                id: pins
                spacing: 1
                focus: true
                Keys.onEscapePressed: bar.folderOpen = false
                Repeater {
                    model: bar.g.launchers
                    delegate: PinTile {
                        g: bar.g
                        iconSize: bar.iconSize
                        height: bar.iconSize + 16
                        visible: index >= bar.shown
                        onActed: bar.folderOpen = false
                        onMenuOpenChanged: bar.menusOpen = Math.max(0, bar.menusOpen + (menuOpen ? 1 : -1))
                    }
                }
            }

            // it closes when it loses focus, except to a pin's own menu (then when that menu closes)
            onActiveChanged: if (!active) closer.restart()
            onVisibleChanged: if (!visible) bar.folderOpen = false
            Timer { id: closer; interval: 100; onTriggered: if (!win.active && bar.menusOpen === 0) bar.folderOpen = false }
            Connections {
                target: bar
                function onMenusOpenChanged() { if (bar.menusOpen === 0) closer.restart() }
            }
            // shown once placed: a window visible from the start flickers in the screen's middle first
            Component.onCompleted: { visible = true; requestActivate() }
        }
    }
}
