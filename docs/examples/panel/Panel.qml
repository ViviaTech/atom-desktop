import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import Atom
import Rice
import YouFocus

// The panel: the time that's left in a ring, and what to do with it. Everything in it is drawn u(n) design pixels large. The arrows and
// a controller find the buttons and the slider by themselves (qml/Atom/SheetPanel.qml).
SheetPanel {
    id: panel
    title: "Focus timer"
    implicitWidth: u(320)
    Component.onCompleted: Focus.watched = true
    Component.onDestruction: Focus.watched = false

    Item {
        Layout.alignment: Qt.AlignHCenter
        Layout.margins: panel.u(8)
        implicitWidth: panel.u(170); implicitHeight: implicitWidth
        component Ring: ShapePath {
            property real part: 1                           // how much of the way round
            fillColor: "transparent"
            strokeWidth: panel.u(8)
            capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: panel.u(85); centerY: centerX; radiusX: panel.u(80); radiusY: radiusX; startAngle: -90; sweepAngle: 360 * part }
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            Ring { strokeColor: C.alpha(panel.pal.fg, 0.1) }
            Ring { strokeColor: Focus.running ? panel.pal.primary : "transparent"; part: 1 - Focus.gone }
        }
        Text {
            anchors.centerIn: parent
            text: Math.floor(Focus.remains / 60) + ":" + String(Focus.remains % 60).padStart(2, "0")
            color: panel.pal.fg
            font.family: Tokens.font.display
            font.weight: Font.ExtraBold
            font.pixelSize: panel.u(40)
            font.features: ({ "tnum": 1 })                  // (digits of one width: the time doesn't dance)
        }
    }
    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        spacing: panel.u(8)
        PanelButton {
            pal: panel.pal; ui: panel.ui
            strong: !Focus.running
            icon: Focus.running ? "stop" : "play_arrow"
            text: Focus.running ? "Stop" : "Start"
            onClicked: Focus.running ? Focus.stop() : Focus.start()
        }
        PanelButton { pal: panel.pal; ui: panel.ui; visible: Focus.running; icon: "add"; text: "5 more"; onClicked: Focus.more(5) }
    }
    // An option of this add-on's: what's changed here is changed on its page in Atom Settings too
    PanelLevel {
        Layout.fillWidth: true
        pal: panel.pal; ui: panel.ui
        icon: "timer"; iconActs: false
        label: "How long"
        value: Focus.minutes / 90
        floor: 5 / 90; step: 5 / 90
        valueText: Math.round(shown * 18) * 5 + " min"
        throttle: 300
        onMoved: v => Prefs.setModuleOpt("you.focus", "minutes", Math.round(v * 18) * 5)
    }
}
