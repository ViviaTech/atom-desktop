import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import Atom
import Rice

// One button on the bar, whichever its config says (`button`, "module/id"): what it's called, its icon and what a click
// does come from the screen's palette (`_buttons`: atom/buttons.py, from the modules' manifests), what it shows live
// from the button's own BarButton (qml/Atom/BarButton.qml), when it has one. The taskbar editor's shelf brings it in.
//
// It leaves the bar while its module is off (not a button that turns the module on) or while it has nothing to press.
PlasmoidItem {
    id: root

    RicePalette { id: pal; output: Screen.name }
    BarContext { id: ctx; widget: root }
    readonly property real uiScale: pal.uiScale * ctx.grow
    readonly property string screenName: Window.window ? Screen.name : ""

    readonly property string which: Plasmoid.configuration.button || ""
    // (kept as text: a palette rewritten with the same buttons changes nothing here)
    readonly property string defText: {
        const l = pal.values && Array.isArray(pal.values._buttons) ? pal.values._buttons : []
        const d = root.which ? l.find(b => b.key === root.which) : null
        return d ? JSON.stringify(d) : ""
    }
    readonly property var def: root.defText ? JSON.parse(root.defText) : null
    readonly property bool moduleOn: !!root.def && (!root.def.module || Prefs.moduleEnabled(root.def.module, root.def.default))
    readonly property bool toggles: !!root.def && root.def.toggle

    Loader {
        id: loader
        active: !!root.def && !!root.def.qml && root.moduleOn
        source: active ? root.def.qml : ""
        onStatusChanged: if (status === Loader.Error) console.warn("Atom button", root.which, "can't load", source)
    }
    readonly property Item live: loader.item
    Binding { target: root.live; property: "pal"; value: pal; when: !!root.live }
    Binding { target: root.live; property: "screenName"; value: root.screenName; when: !!root.live }
    Binding { target: root.live; property: "dry"; value: Shell.debug; when: !!root.live }

    readonly property bool present: !!root.def && (root.toggles || (root.moduleOn && (!root.live || root.live.present)))
    readonly property bool lit: root.toggles && !root.moduleOn ? false : root.live ? root.live.lit : true
    readonly property string label: (root.live && root.live.label) || (root.def ? root.def.label : "Button")
    readonly property string glyphName: (root.live && root.live.icon) || (root.def ? root.def.icon : "extension")
    readonly property string tip: (root.live && root.live.tip)
        || (root.toggles ? (root.moduleOn ? "On. Click to turn it off" : "Off. Click to turn it on") : root.def ? root.def.desc : "")
    readonly property string panel: root.def && root.present ? root.def.panel : ""

    Plasmoid.status: root.present ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.HiddenStatus
    Plasmoid.title: root.label
    toolTipMainText: root.label
    toolTipSubText: root.tip
    preferredRepresentation: compactRepresentation

    // its panel is this button's to open on this screen (the status island drops its own way there meanwhile)
    readonly property string claim: root.panel && root.screenName ? root.panel + "@" + root.screenName : ""
    property string claimed: ""
    onClaimChanged: root.setClaim(root.claim)
    function setClaim(c) {
        if (root.claimed === c)
            return
        const was = root.claimed.split("@"), now = c.split("@")
        root.claimed = c
        if (was.length > 1)
            Shell.take(was[0], was[1], false)
        if (now.length > 1)
            Shell.take(now[0], now[1], true)
    }
    Component.onCompleted: root.setClaim(root.claim)
    Component.onDestruction: root.setClaim("")

    RiceShell {
        id: sh
        onNewData: (source, data) => {
            root.waiting = false
            if ((data["exit code"] ?? 0) !== 0)
                console.warn("Atom button", root.which, "failed:", String(data["stderr"] || "").slice(0, 300))
        }
    }
    property bool waiting: false            // its module is being turned on or off
    onModuleOnChanged: root.waiting = false
    // (a panel opens by the Island itself)
    function press() {
        if (!root.def || root.panel)
            return
        if (Shell.debug)
            console.warn("ATOM button", root.which, root.toggles ? "toggle " + !root.moduleOn : root.def.run.length ? "run " + JSON.stringify(root.def.run) : "click")
        if (root.toggles || root.def.run.length) {
            if (Shell.debug)
                return
            if (root.toggles)
                root.waiting = true
            sh.exec("barbutton", root.toggles
                ? ["python3", sh.home + "/.config/plasma-rice/rice.py", "modules", root.moduleOn ? "disable" : "enable", root.def.module]
                : root.def.run)
        } else if (root.live) {
            root.live.clicked()
        }
    }

    compactRepresentation: Island {
        id: compact
        kind: root.panel
        // the same side padding as every rice bar widget, in whole pixels (the panel sizes a widget to the floor of a
        // fractional width but keeps the room: a hairline of wallpaper)
        Layout.minimumWidth: ctx.upright ? 0 : Math.ceil(glyph.implicitWidth + 2 * Tokens.space.md * root.uiScale)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: ctx.upright ? Math.ceil(glyph.implicitHeight + (ctx.padStart + ctx.padEnd) * root.uiScale) : 0
        Layout.preferredHeight: Layout.minimumHeight
        Layout.fillHeight: !ctx.upright
        Layout.fillWidth: ctx.upright
        cursorShape: Qt.PointingHandCursor
        onClicked: root.press()
        property real wheelRest: 0
        onWheel: wheel => {
            if (!root.live) { wheel.accepted = false; return }
            compact.wheelRest += wheel.angleDelta.y                 // a notch is 120; touchpads send many small ones
            const notches = Math.trunc(compact.wheelRest / 120)
            if (notches === 0) return
            compact.wheelRest -= notches * 120
            root.live.scrolled(notches)
        }
        // among other widgets the island doesn't light up for one of them: the button does
        readonly property bool alone: !ctx.islandInfo || ctx.islandInfo.shownItems < 2
        Rectangle {
            anchors.centerIn: glyph
            width: Math.round(31 * root.uiScale); height: width; radius: width / 2
            visible: !compact.alone
            color: C.alpha(compact.open ? pal.primary : pal.fg, compact.open ? 0.22 : compact.pressed ? 0.16 : compact.containsMouse ? 0.1 : 0)
            Behavior on color { ColorAnimation { duration: Tokens.fast } }
        }
        Text {
            id: glyph
            anchors.centerIn: parent
            anchors.verticalCenterOffset: ctx.upright ? (ctx.padStart - ctx.padEnd) * root.uiScale / 2 : 0
            text: root.glyphName
            color: compact.open ? pal.primary : root.lit ? pal.fg : pal.muted
            opacity: root.waiting || (root.live && root.live.busy) ? 0.5 : 1
            font.family: Tokens.font.icons
            font.pixelSize: Math.round(23 * root.uiScale)
            scale: compact.pressed ? 0.88 : 1
            Behavior on color { ColorAnimation { duration: Tokens.fast } }
            Behavior on scale { NumberAnimation { duration: Tokens.fast; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
        }
        Rectangle {
            visible: !!root.live && root.live.news
            width: Math.round(7 * root.uiScale); height: width; radius: width / 2
            x: glyph.x + glyph.width - width * 0.7
            y: glyph.y + width * 0.2
            color: pal.primary
        }
        MouseArea {         // the middle button (left clicks fall through to the island)
            anchors.fill: parent
            acceptedButtons: Qt.MiddleButton
            onClicked: if (root.live) root.live.middleClicked()
        }
    }
    // never shown (the panel is the shell's), but a panel applet draws nothing without one
    fullRepresentation: Item {}
}
