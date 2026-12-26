import QtQuick
import QtQuick.Layouts
import Rice
import "panels/parts"

// What a panel starts from (docs/ADDONS.md, "Panels"). What's in it stands in a column as wide as the panel, under its title; where
// the screen has no room for all of it, the column scrolls. The arrows and a controller walk everything in it that can be pressed,
// with the person's own ring (panels/parts/Walker.qml): PanelRow, PanelButton, PanelLevel, PanelSwitch and PanelField know how, and so
// does any item of yours that has `focusStop` and activate(). What it's handed: SheetContent.qml.
//
//   SheetPanel {
//       id: tides
//       title: "Tides"
//       PanelRow { pal: tides.pal; ui: tides.ui; glyph: "waves"; title: "High at 17:42"; onClicked: ... }
//   }
SheetContent {
    id: self
    property string title: ""                   // over everything; "": no title
    property alias head: beside.data            // what stands at the title's right
    property alias spacing: body.spacing
    property alias walk: walker                 // walk.first = () => the item the keys start on; walk.refocus() after its rows changed
    default property alias inside: body.data

    implicitWidth: u(380)
    readonly property real over: top.visible ? top.implicitHeight + u(12) : 0
    implicitHeight: Math.min(maxHeight, over + body.implicitHeight)

    Keys.onPressed: event => { event.accepted = walker.press(event.key) }
    function takeKeys(event) { forceActiveFocus(); walker.takeKeys(event) }

    SelectorLayer {
        selector: walker.selector
        anchors.fill: parent
        visible: walker.keyed && !!walker.focusItem
        part: "glow"
        glow: self.pal ? C.alpha(self.pal.primary, 0.3) : "transparent"; blur: self.u(22); spread: self.u(1)
    }
    Item {
        id: all
        anchors.fill: parent
        RowLayout {
            id: top
            width: parent.width
            visible: self.title !== "" || beside.children.length > 0
            spacing: self.u(8)
            Text {
                Layout.fillWidth: true
                Layout.leftMargin: self.u(4)
                text: self.title
                elide: Text.ElideRight
                color: self.pal ? self.pal.fg : "transparent"
                font.family: Tokens.font.display
                font.weight: Font.ExtraBold
                font.pixelSize: self.u(20)
            }
            RowLayout { id: beside; spacing: self.u(8) }
        }
        Flickable {
            id: view
            y: self.over
            width: parent.width
            height: Math.max(0, parent.height - y)
            contentWidth: width
            contentHeight: body.implicitHeight
            interactive: contentHeight > height + 1
            clip: interactive
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: body
                width: view.width
                spacing: self.u(8)
            }
        }
    }
    Walker {
        id: walker
        anchors.fill: parent
        page: all
        view: view
        pal: self.pal; ui: self.ui
        log: self.kind
        first: () => { const ss = stops(); return ss.find(s => { for (let p = s; p; p = p.parent) if (p === body) return true; return false }) || ss[0] || null }
    }
}
