import QtQuick
import Atom
import QtQuick.Effects
import org.kde.kirigami as Kirigami
import Rice

// Atom Home's search results (what the launcher found: SearchList.qml): the selected one large on the left (a card in
// its icon's colour: its name, what it is, and Enter), every one grouped by kind on the right. The launcher keeps the
// selection (selIndex; the arrows walk it); the pointer selects what it's over, a click launches, a right click opens
// the match's menu.
Item {
    id: hs
    required property var launcher
    required property RicePalette rice
    property real unit: 1
    function u(n) { return Math.round(n * unit) }
    readonly property var found: launcher.found
    readonly property var sel: found[launcher.selIndex] ?? null        // the one the card shows: always the one that's lit
    readonly property bool hasResults: found.length > 0
    onSelChanged: if (sel) Reader.say(hs, sel.name + ", " + sel.kind + (sel.desc ? ", " + sel.desc : ""))
    readonly property real contentH: hasResults ? Math.max(card.height, list.contentHeight) : 0   // (the finder's card fits it)

    // the pointer picks a row only when it moves itself: rows scrolling under a resting pointer say "moved" too
    property var pointerAt: null
    function really(area, mouse) {
        const g = area.mapToGlobal(mouse.x, mouse.y), was = pointerAt
        pointerAt = g
        return !!was && (Math.abs(g.x - was.x) > 0.5 || Math.abs(g.y - was.y) > 0.5)
    }

    ImagePalette { id: colors; source: hs.sel ? hs.sel.icon ?? "" : "" }
    readonly property color tint: C.appTint(colors, rice.primary)

    // ---- the selected match, large
    Item {
        id: card
        visible: hs.hasResults && !!hs.sel
        width: hs.u(340)
        height: hs.u(340)
        RectangularShadow { anchors.fill: parent; radius: hs.u(26); blur: hs.u(40); offset.y: hs.u(14); spread: -hs.u(12); color: Qt.rgba(0, 0, 0, 0.55) }
        Rectangle {
            anchors.fill: parent
            radius: hs.u(26)
            gradient: Gradient {
                GradientStop { position: 0; color: C.mix(hs.tint, "#0c1119", 0.62) }
                GradientStop { position: 1; color: C.mix(hs.tint, "#0a0e15", 0.88) }
            }
            border.width: 1
            border.color: C.alpha(hs.rice.edge, 0.12)
        }
        Kirigami.Icon {
            x: hs.u(26); y: hs.u(26)
            width: hs.u(84); height: width
            roundToIconSize: false
            source: hs.sel ? hs.sel.icon ?? "" : ""
            Text {      // one of Atom's own places
                anchors.centerIn: parent
                text: hs.sel ? hs.sel.glyph ?? "" : ""
                color: "#ffffff"
                font.family: Tokens.font.icons
                font.pixelSize: hs.u(68)
            }
        }
        Column {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: hs.u(26) }
            spacing: hs.u(6)
            Text {
                width: parent.width
                text: hs.sel ? hs.sel.name : ""
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: "#ffffff"
                font.family: Tokens.font.display
                font.weight: Font.DemiBold
                font.pixelSize: hs.u(28)
            }
            Text {
                width: parent.width
                visible: text !== ""
                text: hs.sel ? hs.sel.desc || hs.sel.kind : ""
                elide: Text.ElideRight
                color: C.alpha("#ffffff", 0.72)
                font.family: Tokens.font.ui
                font.pixelSize: hs.u(15.5)
            }
            Item { width: 1; height: hs.u(10) }
            Rectangle {
                Accessible.role: Accessible.Button
                Accessible.name: hs.sel && hs.sel.web ? "Search" : "Open"
                Accessible.onPressAction: hs.launcher.activateSelection()
                width: goRow.implicitWidth + hs.u(40)
                height: hs.u(44)
                radius: height / 2
                color: "#f3f6fb"
                Row {
                    id: goRow
                    anchors.centerIn: parent
                    spacing: hs.u(8)
                    Text { anchors.verticalCenter: parent.verticalCenter; text: "keyboard_return"; color: "#0a0d13"; font.family: Tokens.font.icons; font.pixelSize: hs.u(20) }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: hs.sel && hs.sel.web ? "Search" : "Open"; color: "#0a0d13"; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: hs.u(15) }
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: hs.launcher.activateSelection() }
            }
        }
    }

    // ---- every match, by kind
    ListView {
        id: list
        anchors { left: card.right; leftMargin: hs.u(22); right: parent.right; top: parent.top; bottom: parent.bottom }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: hs.found.length
        spacing: 0
        cacheBuffer: 10000          // (every row is made, so its height is the real one)
        opacity: hs.launcher.searching ? 0.6 : 1
        Behavior on opacity { NumberAnimation { duration: Tokens.base } }
        // the arrows bring the selected row into sight, with the name of its kind if it's the first of it
        Connections {
            target: hs.launcher
            function onSelIndexChanged() { if (hs.launcher.selIndex === 0) list.positionViewAtBeginning(); else list.positionViewAtIndex(hs.launcher.selIndex, ListView.Contain) }
        }
        delegate: Column {
            id: group
            required property int index
            readonly property var entry: hs.found[index] ?? ({ name: "", desc: "", kind: "" })
            readonly property bool first: index === 0 || (hs.found[index - 1] ?? entry).kind !== entry.kind
            width: list.width
            Text {
                visible: group.first
                text: String(group.entry.kind).toUpperCase()
                leftPadding: hs.u(14)
                topPadding: hs.u(12)
                bottomPadding: hs.u(6)
                color: hs.rice.muted
                font.family: Tokens.font.ui
                font.weight: Font.DemiBold
                font.pixelSize: hs.u(13)
                font.letterSpacing: hs.u(1.2)
            }
            Rectangle {
                id: match
                readonly property var roles: group.entry.roles          // (the launcher's menu reads them off it)
                readonly property bool selected: hs.launcher.selIndex === group.index
                Accessible.role: Accessible.ListItem
                Accessible.name: group.entry.name
                Accessible.description: group.entry.desc || ""
                Accessible.onPressAction: hs.launcher.openFound(group.entry)
                width: group.width
                height: hs.u(62)
                radius: hs.u(16)
                // the selection is a lit row (a glass fill and a hairline), hover a fainter one: never a
                // ring (that read as a text field)
                color: selected ? C.alpha(hs.rice.fg, 0.12) : mm.containsMouse ? C.alpha(hs.rice.fg, 0.05) : "transparent"
                border.width: selected ? 1 : 0
                border.color: C.alpha(hs.rice.edge, 0.18)
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
                Row {
                    anchors { left: parent.left; leftMargin: hs.u(16); verticalCenter: parent.verticalCenter }
                    spacing: hs.u(14)
                    Kirigami.Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        width: hs.u(36); height: width
                        roundToIconSize: false
                        source: group.entry.icon ?? ""
                        Text {
                            anchors.centerIn: parent
                            text: group.entry.glyph ?? ""
                            color: hs.rice.primary
                            font.family: Tokens.font.icons
                            font.pixelSize: hs.u(28)
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: match.width - hs.u(130)
                        Text {
                            width: parent.width
                            text: group.entry.name
                            elide: Text.ElideRight
                            color: hs.rice.fg
                            font.family: Tokens.font.ui
                            font.weight: Font.DemiBold
                            font.pixelSize: hs.u(17)
                        }
                        Text {
                            width: parent.width
                            visible: text !== ""
                            text: group.entry.desc
                            elide: Text.ElideRight
                            color: hs.rice.fgDim
                            font.family: Tokens.font.ui
                            font.pixelSize: hs.u(14.5)
                        }
                    }
                }
                Rectangle {     // what Enter does, on the selected row
                    anchors { right: parent.right; rightMargin: hs.u(14); verticalCenter: parent.verticalCenter }
                    width: hs.u(30); height: hs.u(24); radius: hs.u(7)
                    color: "transparent"
                    border.width: 1
                    border.color: C.alpha(hs.rice.fg, 0.22)
                    opacity: match.selected ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
                    Text { anchors.centerIn: parent; text: "keyboard_return"; color: hs.rice.fgDim; font.family: Tokens.font.icons; font.pixelSize: hs.u(16) }
                }
                MouseArea {
                    id: mm
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPositionChanged: mouse => { if (hs.really(mm, mouse) && !match.selected) hs.launcher.selectFound(group.index) }
                    onClicked: mouse => {
                        if (mouse.button !== Qt.RightButton) hs.launcher.openFound(group.entry)
                        else if (group.entry.roles) hs.launcher.menu.openFor(match, group.entry.model, group.entry.row)
                    }
                }
            }
        }
    }

    // ---- nothing (once KRunner is done looking)
    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: hs.u(80)
        spacing: hs.u(12)
        visible: !hs.hasResults && !hs.launcher.searching && hs.launcher.query !== ""
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "search_off"; color: C.alpha(hs.rice.fg, 0.35); font.family: Tokens.font.icons; font.pixelSize: hs.u(44) }
        Text { anchors.horizontalCenter: parent.horizontalCenter; text: "Nothing for “" + hs.launcher.query + "”"; color: hs.rice.muted; font.family: Tokens.font.ui; font.pixelSize: hs.u(16) }
    }
}
