import QtQuick
import Rice
import ".."
import "../lights.js" as Lights
import "../places/wall.js" as Wall

// Under the picture on Lighting: the keyboard on the sheet, lit as it is.
Item {
    id: tray
    required property Ui ui
    required property Here c
    required property var host
    readonly property var kb: Wall.keyboard(tray.c)
    readonly property string at: "lights." + (tray.kb ? tray.kb.id : "") + "."
    readonly property bool on: tray.c.moduleOn("keyboard_lights") && !!tray.kb && tray.c.get(tray.at + "on") === true
    readonly property bool hand: tray.c.get(tray.at + "mode") === "manual"
    readonly property var from: { const f = tray.c.get(tray.at + "follow"), s = tray.c.screens.find(x => x.id === f) || tray.c.leading; return (s && s.colours) || {} }
    readonly property string does: {
        if (tray.hand) return tray.c.get(tray.at + "effect") || "static"
        const s = tray.c.get(tray.at + "style")
        return !s || s === "solid" ? "static" : s
    }
    readonly property real bright: Math.max(0.06, Math.min(1, Number(tray.c.get(tray.at + "brightness")) / 100 || 0))
    readonly property color first: tray.hand ? tray.c.get(tray.at + "colour") || tray.host.shownPal.primary : tray.from.primary || tray.host.shownPal.primary
    readonly property color second: tray.hand ? ["two", "gradient"].indexOf(tray.does) >= 0 && tray.c.get(tray.at + "colour2") || tray.first : tray.does === "static" ? tray.first : tray.from.tertiary || tray.host.shownPal.tertiary
    height: board.height
    Rectangle {                                 // the light it throws
        anchors.centerIn: board
        width: board.width * 1.04; height: board.height * 1.3
        radius: height / 2
        opacity: tray.on ? 0.34 * tray.bright : 0
        Behavior on opacity { NumberAnimation { duration: tray.ui.ms(420) } }
        color: "transparent"
        gradient: Gradient { orientation: Gradient.Vertical; GradientStop { position: 0; color: "transparent" } GradientStop { position: 0.45; color: tray.first } GradientStop { position: 1; color: "transparent" } }
    }
    Rectangle {
        id: board
        anchors.horizontalCenter: parent.horizontalCenter
        y: tray.ui.d(2)
        width: Math.min(tray.width, tray.ui.d(1180)); height: keys.height + tray.ui.d(36)
        radius: tray.ui.d(24)
        color: C.mix(tray.ui.pal.surfaceLowest, "#000000", 0.12)
        border { width: 1; color: tray.ui.rim }
        transform: Rotation { origin.x: board.width / 2; origin.y: 0; axis { x: 1; y: 0; z: 0 } angle: 22 }
        LitKeys {
            id: keys
            anchors.centerIn: parent
            width: parent.width - tray.ui.d(40)
            ui: tray.ui
            rows: tray.kb && tray.kb.id === "laptop" ? Lights.LAPTOP : Lights.DESK
            on: tray.on
            effect: tray.does
            bright: tray.bright
            first: tray.first
            second: tray.second
        }
    }
}
