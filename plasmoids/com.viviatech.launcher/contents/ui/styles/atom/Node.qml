import QtQuick
import Atom
import org.kde.kirigami as Kirigami
import Rice

// One place on a ring (Orbit) and the item it holds now, by what that carries: art (a round picture: a game), a glyph (a
// node: a category, an action; on the accent when it's the ring's `marked` one), else an icon; a label under it if it has
// one (not in focus: the caption names it).
// Items rest directly on the ring's line; the ring says where, and how big.
Item {
    id: node
    required property var orbit             // the Orbit (not `ring`: a binding `ring: ring` would bind to itself)
    required property int index             // its place on the ring
    readonly property int place: orbit.placeOf(index)               // the unbounded number of its item
    readonly property int at: orbit.count ? orbit.mod(place, orbit.count) : 0
    readonly property var it: orbit.items[at] || null
    readonly property bool focused: orbit.active && orbit.focusIndex === at
    readonly property bool marked: !!it && orbit.marked === at
    readonly property string kind: !it ? "" : it.art ? "art" : it.glyph ? "glyph" : "icon"
    readonly property var roles: it ? it.roles : null      // (the launcher's menu reads the item's roles off it)
    readonly property var pal: orbit.view.rice
    Spring { id: scaleS; to: node.orbit.scaleOf(node.at); stiffness: 20; epsilon: 0.002; enabled: node.visible && node.orbit.view.visible }
    readonly property real shownScale: scaleS.value
    // the lens round it when it has the focus: its size at rest there x 1.16 (+ the view's margin)
    readonly property real lensSize: width * orbit.focusScale(it) * 1.16
    Accessible.role: Accessible.Button
    Accessible.name: it ? it.name || it.label || "" : ""
    Accessible.onPressAction: node.orbit.clicked(node.at)
    width: orbit.d(orbit.sizeAt(it)) * orbit.view.itemBoost
    height: width
    z: focused ? 2 : 1
    opacity: orbit.fadeAt(place) * orbit.reveal * orbit.fresh
    visible: opacity > 0.01

    // its look: only the one it needs is made (an item used to make every kind and hide all but one: a ring of 19
    // apps was ~130 items, and every category change remade them)
    Loader {
        id: look
        anchors.fill: parent
        scale: node.shownScale
        sourceComponent: node.kind === "icon" ? iconLook : node.kind === "art" ? artLook : node.kind === "glyph" ? glyphLook : null
    }
    Component { id: iconLook; Kirigami.Icon { source: node.it ? node.it.icon : ""; roundToIconSize: false } }
    Component {
        id: artLook
        Kirigami.ShadowedImage {
            radius: width / 2
            source: node.it ? node.it.art : ""
            asynchronous: true
            sourceSize.width: 256
            fillMode: Image.PreserveAspectCrop
            color: "transparent"
            border.width: Math.max(1.5, node.orbit.d(1.5)); border.color: C.alpha(node.pal.fg, 0.42)
            shadow.size: node.orbit.d(26); shadow.yOffset: node.orbit.d(10); shadow.color: Qt.rgba(0, 0, 0, 0.4)
        }
    }
    Component {             // a node: a glyph on a disc of glass
        id: glyphLook
        Rectangle {
            radius: width / 2
            color: node.marked ? node.pal.primary : C.alpha(node.pal.surfaceLowest, 0.55)
            border.width: Math.max(1.5, node.orbit.d(1.5)); border.color: C.alpha(node.pal.fg, node.focused || node.marked ? 0.6 : 0.26)
            Text { anchors.centerIn: parent; text: node.it ? node.it.glyph || "" : ""; color: node.marked ? node.pal.primaryInk : node.pal.fg
                   font.family: Tokens.font.icons; font.pixelSize: parent.width * 0.46 }
        }
    }
    Rectangle {             // pointed out from the caption: its name is under the pointer
        readonly property bool on: node.orbit.active && !node.focused && node.orbit.view.hint === node.at
        anchors.centerIn: parent
        width: parent.width * node.shownScale * 1.16 + node.orbit.d(14); height: width; radius: width / 2
        color: "transparent"
        border.width: Math.max(1.4, node.orbit.d(1.6)); border.color: C.alpha(node.pal.fg, 0.7)
        opacity: on ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Tokens.ms(160) } }
    }
    Text {                  // its name, under it
        visible: !!(node.it && node.it.label)
        opacity: (node.focused ? 0 : 1) * (node.orbit.view.waves ? node.orbit.lit : 1)       // (on a wave: only the ring you're on)
        Behavior on opacity { NumberAnimation { duration: Tokens.ms(200) } }
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * (1 + node.shownScale) / 2 + node.orbit.d(8)
        width: node.orbit.d(120)
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: node.it ? node.it.label || "" : ""
        color: node.marked ? node.pal.fg : node.pal.fgDim
        font.family: Tokens.font.ui; font.weight: node.marked ? Font.DemiBold : Font.Medium; font.pixelSize: Math.max(11, node.orbit.d(14) * node.orbit.view.itemBoost)
    }
    MouseArea {
        anchors.fill: parent
        anchors.margins: -node.orbit.d(16)          // (a bigger target than it looks: the lab's round 5)
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onContainsMouseChanged: containsMouse ? node.orbit.hovered(node.at) : node.orbit.unhovered(node.at)
        onPositionChanged: if (!node.focused) node.orbit.hovered(node.at)
        onPressed: if (Shell.debug) console.warn("ATOM atom node press", node.orbit.index, node.at)
        onClicked: mouse => mouse.button === Qt.RightButton ? node.orbit.rightClicked(node.at, node) : node.orbit.clicked(node.at)
    }
}
