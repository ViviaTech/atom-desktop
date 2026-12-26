pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import ".."
import "../places.js" as Places

// Under the picture on Sounds: the moments that can make one, to hear them.
Item {
    id: tray
    required property Ui ui
    required property Here c
    required property var host
    readonly property var of: (Places.find("sounds").moments || []).slice(0, 7)
    readonly property bool on: tray.c.get("sounds.on") === true
    height: head.height + tray.ui.d(138)
    TrayHead { id: head; ui: tray.ui; name: "Hear them"; hint: tray.on ? "Click one" : "They're off; you can still listen" }
    Row {
        id: line
        y: head.height
        spacing: tray.ui.d(12)
        Repeater {
            model: tray.of
            Press {
                id: pad
                required property var modelData
                readonly property string path: "sounds." + pad.modelData[0]
                readonly property string name: (tray.c.option(pad.path) || {}).name || ""
                readonly property bool sounds: tray.on && tray.c.get(pad.path) === true
                ui: tray.ui
                width: (tray.width - (tray.of.length - 1) * line.spacing) / tray.of.length; height: tray.ui.d(138)
                radius: tray.ui.d(24)
                label: "Hear: " + name
                line: name + (tray.c.get(pad.path) === true ? "." : ": silent.")
                onPressed: { ring.restart(); tray.host.run("hear", pad.path) }
                Rectangle { anchors.fill: parent; radius: pad.radius; color: pad.lit ? tray.ui.g2 : tray.ui.g1; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                Rectangle {
                    id: wave
                    anchors { horizontalCenter: parent.horizontalCenter; verticalCenter: parent.verticalCenter; verticalCenterOffset: -tray.ui.d(10) }
                    width: tray.ui.d(60); height: width; radius: width / 2
                    color: "transparent"
                    border { width: tray.ui.d(2); color: tray.ui.pal.primary }
                    opacity: 0
                    ParallelAnimation {
                        id: ring
                        NumberAnimation { target: wave; property: "scale"; from: 0.5; to: 2.1; duration: tray.ui.ms(900); easing.type: Easing.OutCubic }
                        NumberAnimation { target: wave; property: "opacity"; from: 0.9; to: 0; duration: tray.ui.ms(900); easing.type: Easing.OutQuad }
                    }
                }
                Column {
                    anchors.centerIn: parent
                    width: parent.width - tray.ui.d(12)
                    spacing: tray.ui.d(12)
                    opacity: pad.sounds ? 1 : 0.4
                    Behavior on opacity { NumberAnimation { duration: Tokens.base } }
                    Sym { anchors.horizontalCenter: parent.horizontalCenter; ui: tray.ui; size: 34; text: pad.modelData[1] }
                    Label { width: parent.width; horizontalAlignment: Text.AlignHCenter; ui: tray.ui; weight: Font.DemiBold; text: pad.name }
                }
            }
        }
    }
}
