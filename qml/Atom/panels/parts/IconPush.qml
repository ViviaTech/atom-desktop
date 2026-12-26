import QtQuick
import org.kde.plasma.core as PlasmaCore
import Rice

// A round button with a glyph (pause, stop, send, put away); its name shows as a tooltip, or, without `tips`, as the panel's own
// hint (Tip.qml). `strong`: the one to press; `quiet`: only the glyph until the pointer is on it.
Item {
    id: ib
    required property RicePalette pal
    property real ui: 1
    property string icon: ""
    property string label: ""
    property bool strong: false
    property bool quiet: false
    property bool tips: true
    property real size: 28
    property real part: 0.6                 // how much of it the glyph is
    property color ink: pal.fg
    property color hot: ink                 // ... with the pointer on it
    readonly property alias hovered: m.containsMouse
    readonly property string hint: tips ? "" : label
    signal clicked()
    function u(n) { return Math.round(n * ui) }
    readonly property real radius: height / 2
    readonly property bool focusStop: visible && enabled && opacity > 0.5
    readonly property string stopKind: "button"
    readonly property string stopLabel: ib.label
    function activate() { ib.clicked() }
    Accessible.role: Accessible.Button
    Accessible.name: ib.label
    Accessible.onPressAction: ib.clicked()

    implicitWidth: u(size)
    implicitHeight: u(size)
    opacity: enabled ? 1 : 0.4
    PlasmaCore.ToolTipArea {
        anchors.fill: parent
        active: ib.tips && ib.label !== ""
        mainText: ib.label
        Rectangle {
            anchors.fill: parent
            radius: ib.radius
            color: ib.strong ? C.alpha(ib.pal.primary, m.containsMouse ? 0.88 : 1)
                             : C.alpha(ib.pal.fg, m.pressed ? 0.16 : m.containsMouse ? 0.12 : ib.quiet ? 0 : 0.07)
            Behavior on color { ColorAnimation { duration: Tokens.fast } }
            Text {
                anchors.centerIn: parent
                text: ib.icon
                color: ib.strong ? ib.pal.primaryInk : m.containsMouse ? ib.hot : ib.ink
                font.family: Tokens.font.icons
                font.pixelSize: Math.round(ib.u(ib.size) * ib.part)
            }
        }
        MouseArea { id: m; anchors.fill: parent; enabled: ib.enabled; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.clicked() }
    }
}
