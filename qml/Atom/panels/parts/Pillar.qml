import QtQuick
import Rice

// A tall level (the control center's brightness and volume): it fills from the bottom, its icon at the foot (a press there
// is the icon's action: mute), its value at the top. It shows a Level's state (`level`), so a page listing the same level
// moves with it. With the keys or a controller it's passed over until Enter picks it up (`grabbed`: Control.qml).
Item {
    id: pl
    required property RicePalette pal
    property real ui: 1
    property var level: null                // the Level it shows (null: nothing to set)
    property string name: ""                // "Brightness", "Volume"
    property string icon: level ? level.icon : ""
    property string none: ""                // what it says with nothing to set
    property bool grabbed: false
    readonly property var core: level ? level.core : null
    readonly property bool usable: !!core && level.writable
    readonly property bool dim: !level || level.dim
    readonly property real frac: core ? core.frac : 0
    function u(n) { return Math.round(n * ui) }

    readonly property bool focusStop: visible
    readonly property string stopKind: "pillar"
    readonly property string stopLabel: pl.name
    readonly property string hint: level ? pl.name + " · " + level.label : pl.none
    property alias hovered: m.containsMouse
    readonly property real radius: u(24)
    function stepBy(dir) { if (usable) core.stepBy(dir) }
    function menu() { if (level && level.iconActs) level.iconClicked() }

    implicitWidth: u(70)
    implicitHeight: u(200)
    Accessible.role: Accessible.Slider
    Accessible.name: pl.name
    Accessible.description: level ? level.label : none
    Accessible.onPressAction: menu()
    Accessible.onIncreaseAction: stepBy(1)
    Accessible.onDecreaseAction: stepBy(-1)
    readonly property string valueText: level ? Math.round(core.shown * 100) + "%" : ""

    Rectangle {
        anchors.fill: parent
        radius: pl.radius
        color: C.alpha(pl.pal.fg, m.containsMouse && pl.usable ? 0.12 : 0.09)
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
    }
    Item {          // the fill: the whole shape, cut level at the value
        id: cut
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Math.round(pl.height * pl.frac)
        clip: true
        Behavior on height { enabled: !m.pressed; NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: pl.height
            radius: pl.radius
            color: pl.dim ? C.alpha(pl.pal.fg, 0.2) : C.alpha(pl.pal.primary, 0.82)
            Behavior on color { ColorAnimation { duration: Tokens.base } }
        }
    }
    Rectangle {     // 100 %, when it reaches above that
        visible: !!pl.core && pl.core.range > 1.01
        y: pl.core ? Math.round(pl.height * (1 - 1 / pl.core.range)) : 0
        x: pl.u(14)
        width: pl.width - 2 * x; height: Math.max(1, pl.u(2)); radius: height / 2
        color: C.alpha(pl.pal.fg, 0.35)
    }
    Rectangle {
        anchors.fill: parent
        radius: pl.radius
        color: "transparent"
        border.width: pl.grabbed ? pl.u(2) : 1
        border.color: pl.grabbed ? pl.pal.primary : C.alpha(pl.pal.edge, Tokens.alpha.outline)
    }
    // what's written on it takes the fill's ink once the fill is under it
    function ink(at) { return !pl.dim && cut.height > at ? pl.pal.primaryInk : pl.pal.fg }
    Text {
        id: val
        anchors.horizontalCenter: parent.horizontalCenter
        y: pl.u(13)
        text: pl.core ? Math.round(pl.core.shown * 100) : ""
        color: pl.core && pl.core.shown > 1.005 && !pl.dim ? pl.pal.warn : pl.ink(pl.height - y - height / 2)
        font.family: Tokens.font.ui
        font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
        font.pixelSize: pl.u(13)
    }
    Text {          // picked up with the keys: up and down change it
        visible: pl.grabbed
        anchors { horizontalCenter: parent.horizontalCenter; top: val.bottom; topMargin: pl.u(3) }
        text: "unfold_more"
        color: pl.ink(pl.height - y - height / 2)
        font.family: Tokens.font.icons
        font.pixelSize: pl.u(18)
    }
    Text {
        id: foot
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: pl.u(14) }
        text: pl.icon
        color: pl.level ? pl.ink(pl.u(14) + height / 2) : pl.pal.muted
        font.family: Tokens.font.icons
        font.pixelSize: pl.u(22)
        font.variableAxes: ({ "FILL": 1 })
        scale: m.atFoot && m.containsMouse && pl.level && pl.level.iconActs ? 1.12 : 1
        Behavior on scale { NumberAnimation { duration: Tokens.fast } }
    }
    MouseArea {
        id: m
        anchors.fill: parent
        enabled: pl.usable
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        readonly property bool atFoot: mouseY > height - pl.u(48)
        property real from: 0
        property bool drags: false
        function at(y) { return pl.core.clampV((1 - y / height) * pl.core.heldRange) }
        // the foot is the icon's button until the press moves
        onPressed: mouse => {
            from = mouse.y
            drags = !(pl.level.iconActs && mouse.y > height - pl.u(48))
            if (drags) { pl.core.hold(); pl.core.send(at(mouse.y)) }
        }
        onPositionChanged: mouse => {
            if (!pressed) return
            if (!drags && Math.abs(mouse.y - from) > pl.u(6)) { drags = true; pl.core.hold() }
            if (drags) pl.core.send(at(mouse.y))
        }
        onReleased: { if (drags) { pl.core.flush(); pl.core.letGo() } else pl.level.iconClicked() }
        onCanceled: if (drags) { pl.core.flush(); pl.core.letGo() }
        onWheel: wheel => pl.core.wheel(wheel)
    }
}
