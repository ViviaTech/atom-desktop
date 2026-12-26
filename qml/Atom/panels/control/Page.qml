import QtQuick
import QtQuick.Layouts
import Atom
import Rice
import "../parts"

// A page of the Control Center, opened in place: a way back, its name, a way to the rest in Atom Settings, and what's put in it,
// scrolling where the screen has no room for all of it. One on its way out keeps what it shows until it's gone (`at`).
ColumnLayout {
    id: page
    required property RicePalette pal
    property real ui: 1
    property string open: ""                    // which one is ("": none)
    property string at: ""
    property string title: ""
    property string settings: ""                // Atom Settings' page
    readonly property alias view: scroll
    readonly property real fullHeight: head.implicitHeight + spacing + body.implicitHeight
    default property alias inside: body.data
    signal back()
    signal hinted(Item button, bool on)
    function u(n) { return Math.round(n * ui) }
    onOpenChanged: if (open) at = open
    onVisibleChanged: if (!visible && !open) at = ""
    onAtChanged: scroll.contentY = 0

    spacing: u(10)
    visible: opacity > 0.01
    opacity: open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
    transform: Translate { x: page.open ? 0 : page.u(24); Behavior on x { NumberAnimation { duration: Tokens.slow; easing.type: Tokens.grow } } }

    component Way: IconPush { id: way; pal: page.pal; ui: page.ui; size: 34; part: 0.53; tips: false; onHoveredChanged: page.hinted(way, hovered) }
    RowLayout {
        id: head
        Layout.fillWidth: true
        spacing: page.u(8)
        Way { icon: "arrow_back"; label: "Back"; onClicked: page.back() }
        Text {
            Layout.fillWidth: true
            text: page.title
            color: page.pal.fg
            font.family: Tokens.font.display
            font.weight: Font.DemiBold
            font.pixelSize: page.u(18)
        }
        Way { visible: page.settings !== ""; icon: "tune"; label: "More settings"; onClicked: Shell.settings(page.settings) }
    }
    Flickable {
        id: scroll
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentWidth: width
        contentHeight: body.implicitHeight
        interactive: contentHeight > height + 1
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds
        ColumnLayout { id: body; width: scroll.width; spacing: page.u(8) }
    }
}
