pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."

// Under the picture on Lock and login: what you see from the start of the computer to the desktop. Press one and the picture shows it (Stage `stands_`).
Item {
    id: tray
    required property Ui ui
    required property Here c
    required property var host
    readonly property string now: tray.c.get("here.greet") || "lock"
    readonly property var of: [["boot", "Starting up", "power_settings_new", tray.c.greets.start], ["login", "Signing in", "person", tray.c.greets.login], ["splash", "While it loads", "hourglass_empty", tray.c.get("login.splash") !== "none"], ["lock", "Locked", "lock", true]]
    height: head.height + tray.ui.d(182)
    TrayHead { id: head; ui: tray.ui; name: "What you see, from the start"; hint: "Click one to see it above" }
    Row {
        id: line
        y: head.height
        spacing: tray.ui.d(12)
        Repeater {
            model: tray.of
            Press {
                id: one
                required property var modelData
                ui: tray.ui
                on: tray.now === modelData[0]
                width: (tray.width - 3 * line.spacing) / 4; height: tray.ui.d(182)
                radius: tray.ui.d(18)
                label: modelData[1]
                line: modelData[3] ? "Atom's." : modelData[0] === "splash" ? "Nothing: the desktop comes when it's there." : "The system's own."
                Accessible.role: Accessible.RadioButton
                Accessible.checked: on
                onPressed: tray.c.set("here.greet", modelData[0])
                Rectangle { anchors.fill: parent; radius: one.radius; color: "#000000" }
                RoundImage { visible: one.modelData[3] === true; anchors.fill: parent; radius: one.radius; shadow: false; source: tray.c.model.pic(tray.c.shown.thumb || ""); sourceWidth: 480; fill: "transparent"; opacity: one.lit || one.on ? 0.5 : 0.35; Behavior on opacity { NumberAnimation { duration: Tokens.base } } }
                Sym { anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: tray.ui.d(34) } ui: tray.ui; size: 64; text: one.modelData[2]; color: "#ffffff"; font.variableAxes: ({ FILL: 0, wght: 200 }) }
                Label { anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: tray.ui.d(13) } ui: tray.ui; weight: Font.DemiBold; text: one.modelData[1]; color: "#ffffff" }
                Rectangle { anchors { fill: parent; margins: one.on ? -tray.ui.d(2.5) : 0 } radius: one.radius + (one.on ? tray.ui.d(2.5) : 0); color: "transparent"; border { width: one.on ? tray.ui.d(2.5) : 1; color: one.on ? tray.ui.lens : one.lit ? C.alpha(tray.ui.ink, 0.5) : tray.ui.rim } }
            }
        }
    }
}
