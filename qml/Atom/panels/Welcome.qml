import QtQuick
import QtQuick.Layouts
import Atom
import Rice
import "parts"

// The first steps' card (Atom Welcome says when and what): what a new login still brings, with the way there, up to four
// things to try, each opening the real thing, and the way to all the keys. Keys (and the pad, in desktop mode): the
// panels' walk; Esc or a click elsewhere leaves it small above the taskbar, Done ends it.
FocusScope {
    id: card
    property RicePalette ricePalette: null
    property string screenName: ""
    property real ui: 1
    property string kind: ""
    property var args: ({})
    readonly property RicePalette pal: ricePalette
    readonly property bool middle: true         // (Sheet: in the middle of the screen, not over an island)
    function u(n) { return Math.round(n * ui) }
    implicitWidth: u(700)
    implicitHeight: col.implicitHeight

    function enter() { forceActiveFocus() }
    Binding { target: Welcome; property: "keyed"; value: card.activeFocus && card.Window.active }
    Binding { target: Welcome; property: "looked"; value: over.hovered }
    HoverHandler { id: over }

    Keys.onPressed: event => { event.accepted = walk.press(event.key) }

    component Words: Text { font.family: Tokens.font.ui; color: card.pal.fg; elide: Text.ElideRight }
    component Tile: Rectangle {
        id: tile
        required property var step
        readonly property bool did: Welcome.tried.indexOf(step.id) >= 0
        readonly property bool focusStop: true
        readonly property string stopKind: "tile"
        readonly property string stopLabel: step.title
        function activate() { Welcome.go(step.id) }
        Accessible.role: Accessible.Button
        Accessible.name: step.title + (did ? ", tried" : "")
        Accessible.description: step.sub
        Layout.fillWidth: true
        Layout.preferredWidth: 1                // (both columns alike, whatever their words)
        implicitHeight: card.u(68)
        radius: card.u(18)
        color: C.alpha(card.pal.fg, m.pressed ? 0.13 : m.containsMouse ? 0.1 : 0.05)
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
        Rectangle {
            id: disc
            x: card.u(14)
            anchors.verticalCenter: parent.verticalCenter
            width: card.u(40); height: width; radius: width / 2
            color: tile.did ? C.alpha(card.pal.primary, 0.2) : C.alpha(card.pal.fg, 0.08)
            Text { anchors.centerIn: parent; text: tile.step.glyph; color: tile.did ? card.pal.primary : card.pal.fg; font.family: Tokens.font.icons; font.pixelSize: card.u(21) }
        }
        Column {
            anchors { left: disc.right; leftMargin: card.u(14); right: end.left; rightMargin: card.u(10); verticalCenter: parent.verticalCenter }
            spacing: card.u(2)
            Words { width: parent.width; text: tile.step.title; font.weight: Font.DemiBold; font.pixelSize: card.u(15) }
            Words { width: parent.width; text: tile.step.sub; color: card.pal.fgSmall; font.pixelSize: card.u(12) }
        }
        Row {
            id: end
            anchors { right: parent.right; rightMargin: card.u(14); verticalCenter: parent.verticalCenter }
            spacing: card.u(8)
            Rectangle {
                visible: tile.step.key !== ""
                anchors.verticalCenter: parent.verticalCenter
                width: cap.implicitWidth + card.u(16); height: card.u(26); radius: card.u(8)
                color: C.alpha(card.pal.fg, 0.1)
                border.width: 1
                border.color: C.alpha(card.pal.fg, 0.14)
                Words { id: cap; anchors.centerIn: parent; text: tile.step.key; font.weight: Font.DemiBold; font.pixelSize: card.u(12) }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: tile.did || tile.step.key === ""
                text: tile.did ? "check_circle" : "chevron_right"
                color: tile.did ? card.pal.primary : card.pal.fgDim
                font.family: Tokens.font.icons
                font.pixelSize: card.u(20)
            }
        }
        MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tile.activate() }
    }

    SelectorLayer {             // the focus ring's glow, under the content
        selector: walk.selector
        anchors.fill: parent
        visible: walk.keyed && !!walk.focusItem
        part: "glow"
        glow: C.alpha(card.pal.primary, 0.3); blur: card.u(22); spread: card.u(1)
    }
    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right }
        spacing: card.u(12)
        Words {
            Layout.fillWidth: true
            text: "Atom is on your desktop"
            font.family: Tokens.font.display
            font.weight: Font.DemiBold
            font.pixelSize: card.u(28)
            font.letterSpacing: -0.4 * card.ui
        }
        Rectangle {             // what a new login still brings
            id: out
            visible: Welcome.left.length > 0
            readonly property string what: {
                const l = Welcome.left, all = l.length > 1 ? l.slice(0, -1).join(", ") + " and " + l[l.length - 1] : l[0] || ""
                return all.charAt(0).toUpperCase() + all.slice(1) + (l.length > 1 || /^the shortcuts/.test(all) ? " start" : " starts") + " with your next login."
            }
            Layout.fillWidth: true
            implicitHeight: words.implicitHeight + card.u(26)
            radius: card.u(18)
            color: C.alpha(card.pal.primary, 0.16)
            border.width: 1
            border.color: C.alpha(card.pal.primary, 0.36)
            Rectangle {
                id: mark
                x: card.u(14)
                anchors.verticalCenter: parent.verticalCenter
                width: card.u(40); height: width; radius: width / 2
                color: card.pal.primary
                Text { anchors.centerIn: parent; text: "logout"; color: card.pal.primaryInk; font.family: Tokens.font.icons; font.pixelSize: card.u(20) }
            }
            Column {
                id: words
                anchors { left: mark.right; leftMargin: card.u(14); right: leave.left; rightMargin: card.u(14); verticalCenter: parent.verticalCenter }
                spacing: card.u(2)
                Words { width: parent.width; text: "Log out once to finish"; font.weight: Font.DemiBold; font.pixelSize: card.u(15) }
                Words { width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 3; text: out.what + " Save your work first: it closes your apps."; color: card.pal.fgDim; font.pixelSize: card.u(12) }
            }
            Push {
                id: leave
                anchors { right: parent.right; rightMargin: card.u(14); verticalCenter: parent.verticalCenter }
                pal: card.pal; ui: card.ui
                text: "Log out"
                strong: true
                onClicked: Welcome.logOut()
            }
        }
        Words {
            Layout.topMargin: card.u(4)
            Layout.leftMargin: card.u(4)
            text: ["", "One thing", "Two things", "Three things", "Four things"][Welcome.steps.length] + " to try"
            color: card.pal.fgDim
            font.weight: Font.DemiBold
            font.pixelSize: card.u(11)
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 0.6
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: card.u(10)
            rowSpacing: card.u(10)
            Repeater {
                id: tiles
                model: Welcome.steps.length         // (not the list: a tick would make every tile anew)
                delegate: Tile {
                    required property int index
                    step: Welcome.steps[index] || ({ id: "", title: "", sub: "", glyph: "", key: "" })
                }
            }
        }
        Words {
            Layout.fillWidth: true
            Layout.leftMargin: card.u(4)
            text: "Right-click the desktop for the look, the taskbar and Settings. Meta is the Windows key."
            color: card.pal.fgSmall
            font.pixelSize: card.u(12)
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: card.u(4)
            spacing: card.u(12)
            Push { pal: card.pal; ui: card.ui; icon: "keyboard"; text: "All of Atom's keys"; onClicked: Welcome.keys() }
            Words {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: "You'll find this again in Atom Manager"
                color: card.pal.fgSmall
                font.pixelSize: card.u(12)
            }
            Push { pal: card.pal; ui: card.ui; text: "Done"; strong: Welcome.all && !Welcome.left.length; onClicked: Welcome.finish() }
        }
    }
    Walker {
        id: walk
        anchors.fill: parent
        page: col
        pal: card.pal; ui: card.ui
        log: "welcome"
        first: () => tiles.itemAt(0)
    }
}
