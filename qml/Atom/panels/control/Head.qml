import QtQuick
import QtQuick.Layouts
import Atom
import Rice
import "../parts"

// The Control Center's top row: the battery (or the date), and the ways on, each a button that is only an icon.
RowLayout {
    id: head
    required property RicePalette pal
    property real ui: 1
    property var buttons: []                    // [{ glyph, tip, act }]
    signal pressed(string act)
    signal hinted(Item button, bool on)
    function u(n) { return Math.round(n * ui) }
    readonly property int stopCol: -1
    readonly property bool low: Battery.here && Battery.charge <= 15 && !Battery.charging
    spacing: u(8)

    Text {
        text: Battery.here ? Battery.glyph(15) : "desktop_windows"
        color: head.low ? head.pal.bad : head.pal.fgDim
        font.family: Tokens.font.icons
        font.pixelSize: head.u(20)
    }
    Text {
        Layout.fillWidth: true
        readonly property int mins: Battery.minutes
        text: !Battery.here ? Region.date(new Date(), "dddd, d MMMM")
              : Battery.charge + "%" + (Battery.charging ? "  ·  charging" : mins > 0 ? "  ·  " + Math.floor(mins / 60) + " h " + (mins % 60) + " min left" : "")
        color: head.pal.fg
        elide: Text.ElideRight
        font.family: Tokens.font.ui
        font.weight: Font.DemiBold
        font.pixelSize: head.u(13)
    }
    Repeater {
        model: head.buttons
        delegate: IconPush {
            id: b
            required property var modelData
            pal: head.pal; ui: head.ui
            size: 34; part: 0.53
            tips: false
            icon: modelData.glyph
            label: modelData.tip
            hot: modelData.act === "power" ? head.pal.bad : head.pal.fg
            onClicked: head.pressed(modelData.act)
            onHoveredChanged: head.hinted(b, hovered)
            Timer {     // (the nested tests click them: where they sit once the sheet has settled)
                running: Shell.debug; interval: 1200
                onTriggered: { const q = Shell.rectOf(b, 0, 0, b.width, b.height); console.warn("ATOM control button", b.modelData.act, "at", Math.round(q.x + q.width / 2), Math.round(q.y + q.height / 2)) }
            }
        }
    }
}
