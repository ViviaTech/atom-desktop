import QtQuick
import QtQuick.Window
import org.kde.layershell as LayerShell
import org.kde.plasma.workspace.dbus as DBus

// The keyboard on KDE's login screen for a game controller: only the picture. bin/login-pad.py holds its state, starts this
// and types; it runs as the login screen's user from a root-owned copy, so this file uses nothing else of Atom's (no
// palette, no tokens): the colours and the font are the login screen's own. Drawn without the graphics driver, so plain
// rectangles and text. It lies over the login screen's windows, below the prompt, and never takes the keyboard from them.
// A key pressed with the pointer or a finger goes to the program as if the controller had.
Window {
    id: win
    property var rows: []                   // [[{ t, w (in keys), s (what it says), on (0 | 1 | 2 locked) }]]
    property var at: ({})                   // { shown, screen, r, c, lit: [r, c] | null, typed, altgr }
    readonly property bool wanted: !!at.shown && rows.length > 0
    property real p: wanted ? 1 : 0
    Behavior on p { NumberAnimation { duration: win.wanted ? 260 : 160; easing.type: Easing.OutCubic } }

    function call(member, args) {
        const r = DBus.SessionBus.asyncCall({ service: "org.viviatech.AtomLogin", path: "/Keyboard", iface: "org.viviatech.AtomLogin",
                                              member: member, arguments: args || [] })
        r.finished.connect(() => r.destroy())
    }
    DBus.SignalWatcher {
        busType: DBus.BusType.Session
        service: "org.viviatech.AtomLogin"
        path: "/Keyboard"
        iface: "org.viviatech.AtomLogin"
        function dbusKeys(json) { win.rows = JSON.parse(json) }
        function dbusAt(json) {
            const a = JSON.parse(json)
            const s = Qt.application.screens.find(s => s.name === a.screen)
            if (a.shown && s && win.p === 0) {      // (before it shows; its place too: Qt goes by that)
                win.screen = s
                win.x = s.virtualX
                win.y = s.virtualY
            }
            win.at = a
        }
    }
    Component.onCompleted: call("Ready")

    SystemPalette { id: pal }
    function mix(a, b, t) { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1) }

    // as high as there's room for under the prompt: 35% of the screen
    readonly property int cols: 15
    readonly property real k: Math.min(Screen.height / 1080, Screen.width / 1250)
    readonly property int gap: Math.round(6 * k)
    readonly property int pad: Math.round(16 * k)
    readonly property int keyH: Math.round(54 * k)
    readonly property int unit: Math.round(74 * k)
    readonly property int foot: Math.round(26 * k)
    width: cols * unit - gap + 2 * pad
    height: Math.max(1, rows.length) * (keyH + gap) + foot + 2 * pad
    visible: p > 0
    color: "transparent"
    flags: Qt.FramelessWindowHint

    LayerShell.Window.scope: "atom-login-keyboard"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorBottom
    LayerShell.Window.margins.bottom: Math.round(18 * k)
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone
    LayerShell.Window.activateOnShow: false

    Rectangle {
        id: plate
        anchors.fill: parent
        opacity: win.p
        radius: Math.round(20 * win.k)
        color: pal.window
        border.width: 1
        border.color: win.mix(pal.window, pal.windowText, 0.18)

        Column {
            id: grid
            anchors.horizontalCenter: parent.horizontalCenter
            y: win.pad
            spacing: win.gap
            Repeater {
                id: lines
                model: win.rows.length
                Row {
                    id: line
                    required property int index
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: win.gap
                    function key(c) { return keys.itemAt(c) }
                    Repeater {
                        id: keys
                        model: (win.rows[line.index] || []).length
                        Rectangle {
                            id: key
                            required property int index
                            readonly property var it: (win.rows[line.index] || [])[index] || { t: "", w: 1, s: "", on: 0 }
                            readonly property bool lit: !!win.at.lit && win.at.lit[0] === line.index && win.at.lit[1] === index
                            readonly property bool strong: lit || it.t === "enter"
                            width: Math.round(it.w * win.unit) - win.gap
                            height: win.keyH
                            radius: Math.round(10 * win.k)
                            color: lit ? pal.windowText : strong ? pal.highlight
                                 : win.mix(pal.window, it.on ? pal.highlight : pal.windowText, it.on ? 0.45 : it.t === "char" ? 0.13 : 0.07)
                            Text {
                                anchors.centerIn: parent
                                text: key.it.s
                                color: key.lit ? pal.window : key.strong ? pal.highlightedText : pal.windowText
                                font.pixelSize: Math.round(win.keyH * (key.it.t === "char" || key.it.s.length === 1 ? 0.4 : 0.28))
                                font.weight: Font.DemiBold
                            }
                            Rectangle {     // locked
                                visible: key.it.on === 2
                                anchors { right: parent.right; top: parent.top; margins: Math.round(8 * win.k) }
                                width: Math.round(6 * win.k); height: width; radius: width / 2
                                color: pal.windowText
                            }
                            MouseArea {
                                anchors.fill: parent
                                onPressed: win.call("Down", [line.index + " " + key.index])
                                onReleased: win.call("Up")
                                onCanceled: win.call("Up")
                            }
                        }
                    }
                }
            }
        }

        Rectangle {     // where the controller is: a ring outside the key, gliding from one to the next
            id: ring
            readonly property Item line: (win.rows, lines.count, lines.itemAt(win.at.r || 0))
            readonly property Item key: line ? line.key(win.at.c || 0) : null
            readonly property int out: Math.max(3, Math.round(5 * win.k))
            visible: !!key
            x: key ? grid.x + line.x + key.x - out : 0
            y: key ? grid.y + line.y - out : 0
            width: key ? key.width + 2 * out : 0
            height: key ? key.height + 2 * out : 0
            radius: Math.round(10 * win.k) + out
            color: "transparent"
            border.width: Math.max(2, Math.round(3 * win.k))
            border.color: pal.windowText
            Behavior on x { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        }

        Row {           // the controller's buttons
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: win.pad }
            spacing: Math.round(20 * win.k)
            Repeater {
                model: [["A", "Type"], ["X", "Delete"], ["Y", "Space"], ["LT", "Shift"], ["RT", "AltGr"],
                        ["LB  RB", win.at.typed ? "Cursor" : "User"], ["☰", "Sign in"], ["B", "Close"]].filter(h => h[0] !== "RT" || win.at.altgr)
                Row {
                    required property var modelData
                    spacing: Math.round(7 * win.k)
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(height, name.implicitWidth + Math.round(12 * win.k)); height: Math.round(24 * win.k)
                        radius: height / 2
                        color: "transparent"
                        border.width: 1
                        border.color: win.mix(pal.window, pal.windowText, 0.35)
                        Text {
                            id: name
                            anchors.centerIn: parent
                            text: modelData[0]
                            color: win.mix(pal.window, pal.windowText, 0.8)
                            font { pixelSize: Math.round(13 * win.k); weight: Font.DemiBold }
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData[1]
                        color: win.mix(pal.window, pal.windowText, 0.8)
                        font.pixelSize: Math.round(14 * win.k)
                    }
                }
            }
        }
    }
}
