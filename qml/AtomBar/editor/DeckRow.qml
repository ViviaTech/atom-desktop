pragma ComponentBehavior: Bound
import QtQuick
import org.kde.kirigami as Kirigami
import Rice

// One row of the deck (Deck.qml `rows`): a title, a section header, a style card, a row of chips, a stepper, an
// action, a line of information or one of an island's widgets.
Item {
    id: row
    required property var modelData
    required property int index
    required property var host                  // the Deck
    readonly property var r: row.modelData
    readonly property var w: row.host.w
    readonly property bool focused: row.w.zone === "deck" && row.w.deckRow === row.index
    readonly property bool honoured: row.r.honoured !== false
    width: parent ? parent.width : 0
    height: row.r.type === "title" ? row.w.d(70) : row.r.type === "header" ? row.w.d(36) : row.r.type === "style" ? row.w.d(92)
          : row.r.type === "chips" ? (row.r.label ? row.w.d(30) : 0) + chipFlow.height + row.w.d(14)
          : row.r.type === "stepper" ? row.w.d(84) : row.w.d(48)

    // focus and hover (rows that are one thing: style, action, widget)
    Rectangle {
        anchors.fill: parent
        visible: row.r.type === "style" || row.r.type === "action" || row.r.type === "item"
        radius: row.w.d(16)
        color: row.focused ? row.w.glass2 : row.r.current ? row.w.glass1 : whole.containsMouse ? row.w.glass1 : "transparent"
        border.width: row.focused ? row.w.d(2) : row.r.current ? 1 : 0
        border.color: row.focused ? row.w.lens : row.w.rim
    }
    MouseArea {
        id: whole
        anchors.fill: parent
        visible: row.r.type === "style" || row.r.type === "action" || row.r.type === "item"
        enabled: !row.r.off
        hoverEnabled: true
        onClicked: {
            row.w.zone = "deck"
            row.w.deckRow = row.index
            row.host.act(row.r)
        }
        onContainsMouseChanged: if (containsMouse && row.r.type === "style") row.w.preview(row.r.current ? "" : row.r.key)
    }

    // ---- title ----
    Item {
        anchors.fill: parent
        visible: row.r.type === "title"
        Kirigami.Icon {
            id: titleIcon
            x: row.w.d(8)
            anchors.verticalCenter: parent.verticalCenter
            width: row.r.icon ? row.w.d(40) : 0
            height: row.w.d(40)
            visible: !!row.r.icon
            source: row.r.icon || ""
        }
        Column {
            anchors.left: titleIcon.right
            anchors.leftMargin: row.r.icon ? row.w.d(14) : row.w.d(8)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: row.w.d(4)
            Text {
                width: parent.width
                elide: Text.ElideRight
                text: row.r.label || ""
                font.family: row.w.wide
                font.pixelSize: row.w.d(20)
                font.weight: 650
                font.variableAxes: ({ "wdth": 112, "wght": 650 })
                color: row.w.ink
            }
            Text {
                width: parent.width
                elide: Text.ElideMiddle
                text: row.r.sub || ""
                font.family: row.w.sans
                font.pixelSize: row.w.d(13)
                color: row.w.ink2
            }
        }
    }

    // ---- header ----
    Text {
        visible: row.r.type === "header"
        x: row.w.d(10)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: row.w.d(8)
        text: String(row.r.label || "").toUpperCase()
        font.family: row.w.sans
        font.pixelSize: Math.max(8, row.w.d(11.5))
        font.weight: Font.DemiBold
        font.letterSpacing: row.w.d(1.2)
        color: row.w.ink2
    }

    // ---- a style ----
    Item {
        anchors.fill: parent
        visible: row.r.type === "style"
        Rectangle {
            id: pv
            x: row.w.d(10)
            anchors.verticalCenter: parent.verticalCenter
            width: row.w.d(140)
            height: row.w.d(66)
            radius: row.w.d(11)
            clip: true
            color: row.w.pal.surfaceLowest
            border.width: 1
            border.color: row.w.rim
            Image {
                anchors.fill: parent
                source: row.r.type === "style" && row.w.pal.thumb ? "file://" + row.w.pal.thumb : ""
                sourceSize: Qt.size(row.w.d(280), 0)
                fillMode: Image.PreserveAspectCrop
                verticalAlignment: Image.AlignBottom
                asynchronous: true
            }
            // the style in small: notches along the bottom, the jewel at the start
            Row {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                spacing: row.w.d(4)
                Repeater {
                    model: [[12, true], [30, false], [0, false], [34, false], [24, false], [16, false]]
                    delegate: Rectangle {
                        required property var modelData
                        width: modelData[0] > 0 ? row.w.d(modelData[0]) : pv.width - row.w.d(12 + 30 + 34 + 24 + 16) - 5 * row.w.d(4)
                        height: row.w.d(11)
                        radius: row.w.d(4)
                        visible: modelData[0] > 0
                        color: modelData[1] ? row.w.primary : C.alpha(row.w.pal.surfaceLowest, 0.78)
                    }
                }
            }
        }
        Column {
            anchors.left: pv.right
            anchors.leftMargin: row.w.d(14)
            anchors.right: parent.right
            anchors.rightMargin: row.w.d(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: row.w.d(5)
            Text {
                text: (row.r.label || "") + (row.r.current ? "  ·  on" : "")
                font.family: row.w.sans
                font.pixelSize: row.w.d(16)
                font.weight: Font.DemiBold
                color: row.w.ink
            }
            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                elide: Text.ElideRight
                text: row.r.sub || ""
                font.family: row.w.sans
                font.pixelSize: row.w.d(13)
                lineHeight: 1.2
                color: row.w.ink2
            }
        }
    }

    // ---- chips ----
    Text {
        visible: row.r.type === "chips" && !!row.r.label
        x: row.w.d(10)
        y: row.w.d(6)
        text: row.r.label || ""
        font.family: row.w.sans
        font.pixelSize: row.w.d(13.5)
        font.weight: Font.Medium
        color: row.w.ink2
    }
    Flow {
        id: chipFlow
        visible: row.r.type === "chips"
        x: row.w.d(6)
        y: row.r.label ? row.w.d(30) : row.w.d(4)
        width: parent.width - row.w.d(12)
        spacing: row.w.d(6)
        Repeater {
            model: row.r.type === "chips" && row.honoured ? row.r.options : []
            delegate: Rectangle {
                id: chip
                required property var modelData
                required property int index
                readonly property bool on: chip.modelData.value === row.r.value
                readonly property bool focused: row.focused && row.w.deckChip === chip.index
                width: chipText.implicitWidth + row.w.d(26)
                height: row.w.d(36)
                radius: height / 2
                color: chip.on ? C.alpha(row.w.primary, row.w.light ? 0.22 : 0.26) : chipArea.containsMouse ? row.w.glass2 : row.w.glass1
                border.width: chip.focused ? row.w.d(2) : chip.on ? 1 : 0
                border.color: chip.focused ? row.w.lens : C.alpha(row.w.primary, 0.6)
                Text {
                    id: chipText
                    anchors.centerIn: parent
                    text: chip.modelData.label
                    font.family: row.w.sans
                    font.pixelSize: row.w.d(14)
                    font.weight: chip.on ? Font.DemiBold : Font.Normal
                    color: row.w.ink
                }
                MouseArea {
                    id: chipArea
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: {
                        row.w.zone = "deck"
                        row.w.deckRow = row.index
                        row.w.deckChip = chip.index
                        row.host.pick(row.r, chip.modelData.value)
                    }
                }
            }
        }
        Text {
            visible: row.r.type === "chips" && !row.honoured
            height: row.w.d(36)
            verticalAlignment: Text.AlignVCenter
            text: "the style decides"
            font.family: row.w.sans
            font.pixelSize: row.w.d(13.5)
            font.italic: true
            color: C.alpha(row.w.ink2, 0.8)
        }
    }

    // ---- stepper ----
    Item {
        anchors.fill: parent
        visible: row.r.type === "stepper"
        Rectangle {
            anchors.fill: parent
            radius: row.w.d(16)
            color: row.focused ? row.w.glass2 : "transparent"
            border.width: row.focused ? row.w.d(2) : 0
            border.color: row.w.lens
        }
        Text {
            x: row.w.d(10)
            y: row.w.d(8)
            text: row.r.label || ""
            font.family: row.w.sans
            font.pixelSize: row.w.d(13.5)
            font.weight: Font.Medium
            color: row.w.ink2
        }
        Row {
            x: row.w.d(6)
            y: row.w.d(34)
            spacing: row.w.d(10)
            visible: row.honoured
            Repeater {
                model: [-1, 0, 1]
                delegate: Item {
                    id: part
                    required property int modelData
                    width: part.modelData === 0 ? row.w.d(84) : row.w.d(40)
                    height: row.w.d(40)
                    Rectangle {
                        anchors.fill: parent
                        visible: part.modelData !== 0
                        radius: height / 2
                        color: stepArea.containsMouse ? row.w.glass2 : row.w.glass1
                    }
                    Text {
                        anchors.centerIn: parent
                        text: part.modelData === 0 ? Math.round(row.r.value || 0) + " px" : part.modelData < 0 ? "−" : "+"
                        font.family: row.w.sans
                        font.pixelSize: part.modelData === 0 ? row.w.d(16) : row.w.d(20)
                        font.weight: Font.DemiBold
                        color: row.w.ink
                    }
                    MouseArea {
                        id: stepArea
                        anchors.fill: parent
                        visible: part.modelData !== 0
                        hoverEnabled: true
                        onClicked: {
                            row.w.zone = "deck"
                            row.w.deckRow = row.index
                            row.host.step(row.r, part.modelData)
                        }
                    }
                }
            }
        }
        Text {
            x: row.w.d(10)
            y: row.w.d(40)
            visible: !row.honoured
            text: "the style decides"
            font.family: row.w.sans
            font.pixelSize: row.w.d(13.5)
            font.italic: true
            color: C.alpha(row.w.ink2, 0.8)
        }
    }

    // ---- action, a widget of an island ----
    Item {
        anchors.fill: parent
        visible: row.r.type === "action" || row.r.type === "item"
        opacity: row.r.off ? 0.4 : 1
        Kirigami.Icon {
            id: actIcon
            x: row.w.d(14)
            anchors.verticalCenter: parent.verticalCenter
            width: row.w.d(22)
            height: width
            source: row.r.icon || ""
            visible: !!row.r.icon
            color: row.r.danger ? row.w.danger : row.w.ink
            isMask: row.r.type === "action"
        }
        Text {
            anchors.left: actIcon.right
            anchors.leftMargin: row.w.d(12)
            anchors.right: parent.right
            anchors.rightMargin: row.w.d(10)
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            text: row.r.label || ""
            font.family: row.w.sans
            font.pixelSize: row.w.d(15)
            font.weight: Font.Medium
            color: row.r.danger ? row.w.danger : row.w.ink
        }
    }

    // ---- information ----
    Item {
        anchors.fill: parent
        visible: row.r.type === "info"
        Text {
            x: row.w.d(10)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.6
            wrapMode: Text.WordWrap
            text: row.r.label || ""
            font.family: row.w.sans
            font.pixelSize: row.w.d(13.5)
            color: row.w.ink2
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: row.w.d(10)
            anchors.verticalCenter: parent.verticalCenter
            text: row.r.value || ""
            font.family: row.w.sans
            font.pixelSize: row.w.d(14)
            font.weight: Font.DemiBold
            color: row.w.ink
        }
    }
}
