import QtQuick

// Wraps a popup's content and brings it in when the popup opens: a fade and a 6 px rise,
// no overshoot. Given the screen's palette, a faint aurora of its colours glows behind the top
// (Aurora), on the sheet's own glass: the sheet has a place for it (`sheetLight`, qml/Atom/Sheet.qml).
// Anchor it like the content it holds.
//
//   PopupIn { anchors.fill: parent; active: root.expanded; ricePalette: pal; ColumnLayout { ... } }
Item {
    id: pin
    property bool active: false             // bind to the applet's `expanded`
    property real rise: 6
    property RicePalette ricePalette: null
    default property alias content: body.data
    readonly property Item ground: {
        let p = pin.parent
        while (p && p.sheetLight === undefined) p = p.parent
        return p ? p.sheetLight : null
    }

    Aurora {
        parent: pin.ground                  // (none: no light)
        anchors.fill: parent
        radius: pin.ground ? pin.ground.radius : 0
        visible: pin.ricePalette !== null
        ricePalette: pin.ricePalette
        opacity: body.opacity
        drift: pin.drift
    }
    property real drift: 1
    Item {
        id: body
        anchors.fill: parent
        transform: Translate { id: lift }
    }
    function play() {
        if (Tokens.speed <= 0) { body.opacity = 1; lift.y = 0; drift = 1; return }
        anim.restart();
    }
    ParallelAnimation {
        id: anim
        NumberAnimation { target: body; property: "opacity"; from: 0; to: 1; duration: Tokens.base; easing.type: Tokens.enter }
        NumberAnimation { target: lift; property: "y"; from: pin.rise; to: 0; duration: Tokens.slow; easing.type: Tokens.enter }
        NumberAnimation { target: pin; property: "drift"; from: 0; to: 1; duration: Tokens.ms(900); easing.type: Easing.OutCubic }
    }
    onActiveChanged: if (active) play()
    Component.onCompleted: if (active) play()
}
