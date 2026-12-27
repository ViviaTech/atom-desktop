import QtQuick
import QtQuick.Shapes
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import Atom
import Rice

// One pinned launcher (a row of g.launchers), lit when its app runs anywhere (dots, a glow or an
// underline, in the app's own colour), or an open app that isn't pinned (taskbar.windows). Used on the bar and in the folder of pins that don't fit
// (BarLaunchers). Nothing in here may loop smoothly: the "launching" wait is a stepped blink.
Item {
    id: lb
    required property int index
    required property var model
    property var g                          // the Glimpse root
    property int iconSize: 32
    property string side: ""                // the screen's edge the bar stands on ("left", "right"; "" = it lies)
    signal acted()                          // clicked through to an app (the folder closes)
    readonly property bool menuOpen: menu.status !== PlasmaExtras.Menu.Closed    // the folder stays open for it

    readonly property var info: g.infoFor(model.AppId, model.LauncherUrlWithoutIcon, g.running)
    readonly property int count: info ? info.count : 0
    readonly property bool pinned: model.IsLauncher === true
    readonly property bool focused: info ? info.active : false
    readonly property bool attention: info ? info.attention : false
    readonly property color tint: C.appTint(colors, g.cFg)     // the app's own colour, as in the top band
    Kirigami.ImageColors { id: colors; source: lb.model.decoration }
    property bool launching: false
    width: iconSize + 12
    Accessible.role: Accessible.Button
    Accessible.name: model.AppName || model.display || ""
    Accessible.description: attention ? i18n("Wants your attention") : unread ? i18np("1 new", "%1 new", unread) : focused ? i18n("In front")
                          : count ? i18np("1 window", "%1 windows", count) : i18n("Not running")
    Accessible.onPressAction: lb.press()
    onCountChanged: {
        if (count > 0 && launching) { launching = false; arrive.restart() }
    }

    function launch(newInstance) {
        g.leaveLauncher()
        const idx = g.launchers.mapToSource(g.launchers.index(lb.index, 0))
        if (newInstance) g.launcherTasks.requestNewInstance(idx)
        else g.launcherTasks.requestActivate(idx)
        launching = lb.count === 0     // single-window apps never show a second one
        launchTimeout.restart()
    }
    function press() {
        if (count === 0) launch(false)
        else g.actOnApp(model.AppId, model.LauncherUrlWithoutIcon)
        acted()
    }
    Timer { id: launchTimeout; interval: 6000; onTriggered: lb.launching = false }

    Rectangle {
        anchors.centerIn: parent
        width: lb.iconSize + 8
        height: width
        radius: Tokens.radius.sm
        // (standing, where the dash under it is small, the app in front has a ground of its own colour too)
        color: ma.pressed || ma.containsMouse || !lb.side || !lb.focused ? C.alpha(lb.g.cFg, ma.pressed ? Tokens.alpha.press : ma.containsMouse ? Tokens.alpha.hover : 0)
                                                                        : C.alpha(lb.tint, 0.2)
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
    }
    Shape {          // "glow" mark
        id: glow
        anchors.centerIn: icon
        width: lb.iconSize * 1.7
        height: width
        visible: lb.g.cfg.launcherMark === "glow" && lb.count > 0
        opacity: lb.focused ? 1 : 0.5
        Behavior on opacity { NumberAnimation { duration: Tokens.base } }
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: glow.width / 2; centerY: glow.height / 2; centerRadius: glow.width / 2
                focalX: centerX; focalY: centerY
                GradientStop { position: 0; color: C.alpha(lb.attention ? lb.g.cRed : lb.tint, 0.6) }
                GradientStop { position: 1; color: "transparent" }
            }
            PathRectangle { x: 0; y: 0; width: glow.width; height: glow.height }
        }
    }
    Kirigami.Icon {
        id: icon
        anchors.centerIn: parent
        width: lb.iconSize
        height: width
        source: lb.model.decoration
        // waiting for the app to show up: a stepped blink, two repaints a second
        opacity: lb.launching && blink.on ? 0.4 : 1
        property real mag: ma.pressed ? 0.88 : ma.containsMouse ? 1.1 : 1
        Behavior on mag { SpringAnimation { spring: 4; damping: 0.5; epsilon: 0.002 } }
        scale: mag
        transform: [
            Translate {     // (away from the screen's edge)
                id: lift
                property real by: ma.containsMouse && !ma.pressed ? 2 : 0
                Behavior on by { SpringAnimation { spring: 4; damping: 0.5; epsilon: 0.05 } }
                x: lb.side === "left" ? by : lb.side === "right" ? -by : 0
                y: lb.side ? 0 : -by
            },
            Scale { id: arriveScale; origin.x: icon.width / 2; origin.y: icon.height }
        ]
    }
    Timer {
        id: blink
        property bool on: false
        interval: 500
        repeat: true
        running: lb.launching && Tokens.speed > 0
        onTriggered: on = !on
        onRunningChanged: on = false
    }
    SequentialAnimation {         // ...and a small hop when it does
        id: arrive
        ParallelAnimation {
            NumberAnimation { target: arriveScale; property: "yScale"; to: 1.12; duration: Tokens.fast; easing.type: Tokens.enter }
            NumberAnimation { target: arriveScale; property: "xScale"; to: 0.94; duration: Tokens.fast; easing.type: Tokens.enter }
        }
        ParallelAnimation {
            NumberAnimation { target: arriveScale; property: "yScale"; to: 1; duration: Tokens.slow; easing.type: Tokens.enter }
            NumberAnimation { target: arriveScale; property: "xScale"; to: 1; duration: Tokens.slow; easing.type: Tokens.enter }
        }
    }
    // its marks lie on the side of the screen's edge
    function markX(w) { return lb.side === "right" ? lb.width - w - 2 : lb.side === "left" ? 2 : (lb.width - w) / 2 }
    function markY(h) { return lb.side ? (lb.height - h) / 2 : lb.height - h - 2 }
    Grid {           // "dots" mark: one per window (max 3); dash = focused
        x: lb.markX(width)
        y: lb.markY(height)
        columns: lb.side ? 1 : -1
        rows: lb.side ? -1 : 1
        spacing: 2
        visible: lb.g.cfg.launcherMark === "dots"
        Repeater {
            model: Math.min(lb.count, 3)
            delegate: Rectangle {
                required property int index
                readonly property bool lead: index === 0 && lb.focused
                property real span: lead ? (lb.side ? Math.round(lb.iconSize * 0.5) : 10) : 4
                width: lb.side ? 4 : span
                height: lb.side ? span : 4
                radius: 2
                color: lb.attention ? lb.g.cRed : lead ? Qt.lighter(lb.tint, 1.1) : C.alpha(lb.tint, 0.75)
                Behavior on span { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
                Behavior on color { ColorAnimation { duration: Tokens.base } }
                scale: 0
                Component.onCompleted: popIn.start()
                NumberAnimation on scale { id: popIn; running: false; to: 1; duration: Tokens.base; easing.type: Tokens.enter }
            }
        }
    }
    Rectangle {      // "underline" mark
        property real span: lb.focused ? lb.iconSize * 0.9 : lb.iconSize * 0.45
        Behavior on span { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
        visible: lb.g.cfg.launcherMark === "underline" && lb.count > 0
        x: lb.markX(width)
        y: lb.markY(height)
        width: lb.side ? 2 : span
        height: lb.side ? span : 2
        radius: 1
        color: lb.attention ? lb.g.cRed : lb.focused ? lb.tint : C.alpha(lb.tint, 0.6)
    }

    // what it has that you haven't seen (Atom Notify), on its corner
    readonly property int unread: Prefs.get("taskbar.pins.badge", g.pal)
        ? Notify.unreadFor([lb.model.AppName, lb.model.AppId, String(lb.model.LauncherUrlWithoutIcon || "").replace(/^.*[:/]/, "")].filter(n => n).map(n => String(n).replace(/\.desktop$/, ""))) : 0
    NewsCount {
        pal: lb.g.pal
        ui: Math.max(1, lb.iconSize / 26)
        count: lb.unread
        x: icon.x + icon.width * 0.9 - width / 2; y: icon.y + icon.height * 0.12 - height / 2
    }

    PlasmaCore.ToolTipArea {
        anchors.fill: parent
        mainText: lb.model.AppName || lb.model.display || ""
        readonly property var open: containsMouse && lb.count && !lb.g.drawer ? lb.g.namesOf(lb.model.AppId, lb.model.LauncherUrlWithoutIcon).map(w => w.title).filter(t => t) : []
        subText: open.length ? open.slice(0, 6).join("\n") + (open.length > 6 ? "\n" + i18n("and %1 more", open.length - 6) : "")
                 : lb.count ? i18np("1 window · middle-click for a new one", "%1 windows · middle-click for a new one", lb.count) : i18n("Not running")
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) { menu.windows = lb.g.namesOf(lb.model.AppId, lb.model.LauncherUrlWithoutIcon); menu.openRelative(); return }
                if (mouse.button !== Qt.MiddleButton) { lb.press(); return }
                lb.launch(true)
                lb.acted()
            }
        }
    }
    PlasmaExtras.Menu {
        id: menu
        visualParent: lb
        property var windows: []
        readonly property Instantiator each: Instantiator {        // (several: each by its name)
            model: menu.windows.length > 1 ? menu.windows.slice(0, 12) : []
            delegate: PlasmaExtras.MenuItem {
                required property var modelData
                text: modelData.title.length > 60 ? modelData.title.slice(0, 58) + "…" : modelData.title
                icon: "window"
                onClicked: { lb.g.showWindow(modelData.id); lb.acted() }
            }
            onObjectAdded: (index, object) => menu.addMenuItem(object, anew)
            onObjectRemoved: (index, object) => menu.removeMenuItem(object)
        }
        PlasmaExtras.MenuItem {
            id: anew
            text: i18n("New window")
            icon: "window-new"
            onClicked: { lb.launch(true); lb.acted() }
        }
        PlasmaExtras.MenuItem {
            text: lb.pinned ? i18n("Unpin from the taskbar") : i18n("Pin to the taskbar")
            icon: lb.pinned ? "window-unpin" : "window-pin"
            onClicked: if (lb.pinned) lb.g.removeLauncherAt(lb.index); else lb.g.addLauncher(lb.model.LauncherUrlWithoutIcon)
        }
        PlasmaExtras.MenuItem {
            visible: lb.count > 0
            text: menu.windows.length > 1 ? i18n("Close all %1 windows", menu.windows.length) : i18n("Close")
            icon: "window-close"
            onClicked: { lb.g.closeWindows(menu.windows.map(w => w.id)); lb.acted() }
        }
    }
}
