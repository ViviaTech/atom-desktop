import QtQuick
import QtQuick.Effects
import Atom
import Rice

// Atom's caption, left of the atom, centred on it: where you are ("Pinned  3 of 10"), the name in Hubot Sans (at
// most two lines) or a game's own logo, what it is, its facts (a value over a word), and what A and X do: with the pointer
// those fade out where they are, their room stays (the item itself is the button then, a right click its menu). It slides in
// a little whenever its content changes.
// content: { where: [strong, ...], name, logo, desc, facts: [[value, label, swatch?]], acts: [[pad, label]] }; stage.act(i) does one.
// With `list` in it (a ring that shows only icons: Apps, the search) it's the ring read as a list instead: Names.qml.
Item {
    id: cap
    required property var stage
    property var content: ({})
    readonly property var rice: cap.stage.look
    // Monotonic caption scale from Layout.js (never inverts when capWidth adjusts, always bounded cleanly to the corridor)
    function d(px) { return cap.stage.capD ? cap.stage.capD(px) : cap.stage.d(px) }
    readonly property real fitK: 1
    readonly property real uiK: 1
    x: cap.stage.side
    readonly property real minY: cap.stage.topBarBottom + (cap.stage.cd ? cap.stage.cd(16) : cap.d(16))
    readonly property real lowest: cap.stage.height - (cap.stage.hintsReserve || cap.d(76))
    readonly property real maxY: Math.max(minY, lowest - height)
    readonly property bool listed: !!cap.content.list
    y: Math.max(minY, Math.min(maxY, cap.stage.atomAt.y - (listed ? names.middle : col.height / 2)))
    width: cap.stage.capWidth
    height: listed ? names.height : col.height
    property bool pad: false                // the keys it shows are a controller's (as they were, while the pointer's in use)
    readonly property string input: cap.stage.input
    onInputChanged: if (input !== "pointer") pad = input === "pad"
    function chip(padKey) { return pad ? padKey : ({ A: "Enter", X: "Menu" }[padKey] || padKey) }
    // Rightmost painted edge in stage coordinates (debug/test verification; zero live-binding overhead)
    function measureRight() {
        let right = cap.x
        function walk(item, ox) {
            if (!item || !item.visible) return
            const children = item.children || []
            if (children.length === 0 || item.paintedWidth !== undefined) {
                const w = item.paintedWidth !== undefined ? Math.min(item.width, item.paintedWidth) : item.width
                if (w > 0) right = Math.max(right, ox + w)
            }
            for (let i = 0; i < children.length; i++) {
                const c = children[i]
                if (c && c.visible) walk(c, ox + c.x)
            }
        }
        walk(listed ? names : col, cap.x)
        return right
    }
    property int swaps: 0
    property string kind: ""                // (a list that moves on slides by itself: Names.qml)
    onContentChanged: {
        const k = content.list ? "list " + ((content.where || [])[0] || "") : ""
        swaps++
        if (!k || k !== kind) { slide.restart(); if (k) names.settle() }
        kind = k
    }
    property real slideT: 1
    NumberAnimation { id: slide; target: cap; property: "slideT"; from: 0; to: 1; duration: Tokens.ms(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }

    Names {
        id: names
        cap: cap
        width: parent.width
        visible: cap.listed
        content: cap.listed ? cap.content : ({})
        opacity: cap.slideT
        transform: Translate { x: (1 - cap.slideT) * -cap.d(22) }
    }

    Column {
        id: col
        visible: !cap.listed
        width: parent.width
        spacing: 0
        opacity: cap.slideT
        transform: Translate { x: (1 - cap.slideT) * -cap.d(22) }
        Where { cap: cap; width: col.width; words: cap.content.where || []; bottomPadding: cap.d(18) * cap.uiK }
        Image {             // a game's own logo (soft dark shadow on light themes so white Steam logos stay legible)
            visible: !!cap.content.logo && status === Image.Ready
            source: cap.content.logo || ""
            asynchronous: true
            fillMode: Image.PreserveAspectFit
            horizontalAlignment: Image.AlignLeft
            sourceSize.width: Math.max(64, Math.round(Math.min(col.width, cap.d(520) * cap.fitK)))
            width: Math.min(col.width, cap.d(520) * cap.fitK, implicitWidth)
            property real tall: 0.4         // (of itself, once it's read: an implicitHeight in the binding goes round in circles)
            onStatusChanged: if (status === Image.Ready && implicitWidth > 0) tall = implicitHeight / implicitWidth
            height: Math.min(cap.d(170) * cap.fitK, width * tall)
            layer.enabled: visible && cap.rice.light
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: Qt.rgba(0, 0, 0, 0.55)
                shadowBlur: 0.65
                shadowHorizontalOffset: 0
                shadowVerticalOffset: cap.d(2)
                shadowScale: 1.02
            }
        }
        Item { width: 1; height: cap.content.logo ? cap.d(18) * cap.uiK : 0 }
        BigName {
            cap: cap
            visible: !cap.content.logo
            width: col.width
            text: cap.content.name || ""
            bottomPadding: cap.d(14)
        }
        Text {
            visible: !!cap.content.desc
            width: Math.min(col.width, cap.d(680) * cap.fitK)
            text: cap.content.desc || ""
            color: cap.rice.fgDim
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.family: Tokens.font.ui
            font.pixelSize: Math.max(13, cap.d(20) * cap.uiK)
            lineHeight: 1.15
            bottomPadding: cap.d(34) * cap.uiK
        }
        Flow {              // facts: a value over a word (wraps cleanly on narrow captions)
            visible: (cap.content.facts || []).length > 0
            width: col.width
            spacing: 0
            bottomPadding: cap.d(28) * cap.uiK
            Repeater {
                model: cap.content.facts || []
                Item {
                    id: factItem
                    required property var modelData
                    readonly property real gapX: cap.d(44) * cap.uiK
                    readonly property real swW: modelData[2] ? (cap.d(22) * cap.uiK + cap.d(10) * cap.uiK) : 0
                    TextMetrics {
                        id: factValTm
                        text: String(factItem.modelData[0] ?? "")
                        font.family: cap.stage.wideFamily
                        font.pixelSize: Math.max(18, cap.d(30) * cap.uiK)
                        font.variableAxes: cap.stage.wide(112, 600)
                        font.features: ({ "tnum": 1 })
                    }
                    TextMetrics {
                        id: factLblTm
                        text: String(factItem.modelData[1] ?? "")
                        font.family: Tokens.font.ui
                        font.pixelSize: Math.max(11.5, cap.d(14.5) * cap.uiK)
                    }
                    readonly property real innerW: Math.min(col.width, Math.max(Math.ceil(factValTm.advanceWidth) + swW + 4, Math.ceil(factLblTm.advanceWidth) + 2))
                    width: Math.min(col.width, innerW + gapX)
                    height: factCol.implicitHeight + cap.d(12) * cap.uiK
                    Column {
                        id: factCol
                        width: factItem.innerW
                        spacing: cap.d(4)
                        Row {
                            width: parent.width
                            spacing: cap.d(10) * cap.uiK
                            Rectangle {
                                visible: !!factItem.modelData[2]
                                width: cap.d(22) * cap.uiK; height: width; radius: width / 2
                                color: factItem.modelData[2] || "transparent"
                                anchors.verticalCenter: parent.verticalCenter
                                border.width: 1; border.color: C.alpha("#ffffff", 0.25)
                            }
                            Text {
                                width: Math.max(0, parent.width - factItem.swW)
                                text: factValTm.text
                                elide: Text.ElideRight
                                color: cap.rice.fg
                                font: factValTm.font
                            }
                        }
                        Text {
                            width: parent.width
                            text: factLblTm.text
                            elide: Text.ElideRight
                            color: cap.rice.fgDim
                            font: factLblTm.font
                        }
                    }
                }
            }
        }
        Flow {              // what A and X do
            width: col.width
            opacity: cap.stage.keysShown && !Shell.looking ? 1 : 0           // (not what the keys do while it's only looked at)
            enabled: opacity > 0.5
            Behavior on opacity { NumberAnimation { duration: Tokens.ms(200) } }
            spacing: cap.d(8)
            Repeater {
                model: cap.content.acts || []
                Rectangle {
                    id: act
                    required property var modelData
                    required property int index
                    readonly property bool lit: index === 0
                    Accessible.role: Accessible.Button
                    Accessible.name: String(modelData[1])
                    Accessible.onPressAction: cap.stage.act(index)
                    readonly property string chipText: cap.chip(String(act.modelData[0]))
                    TextMetrics {
                        id: actChipTm
                        text: act.chipText
                        font.family: Tokens.font.ui; font.weight: Font.Bold; font.pixelSize: Math.max(10.5, cap.d(12.5) * cap.uiK)
                    }
                    TextMetrics {
                        id: actLblTm
                        text: String(act.modelData[1])
                        font.family: Tokens.font.ui; font.weight: act.lit ? Font.DemiBold : Font.Medium; font.pixelSize: Math.max(13, cap.d(17) * cap.uiK)
                    }
                    readonly property real chipH: cap.d(26) * cap.uiK
                    readonly property real chipW: Math.max(chipH, Math.ceil(actChipTm.advanceWidth) + cap.d(12) * cap.uiK)
                    readonly property real padX: cap.d(13) * cap.uiK
                    readonly property real rowGap: cap.d(10) * cap.uiK
                    width: Math.min(col.width, chipW + rowGap + Math.ceil(actLblTm.advanceWidth) + 2 + padX * 2)
                    height: cap.d(46) * cap.uiK; radius: height / 2
                    color: C.alpha(cap.rice.fg, am.containsMouse ? 0.12 : 0)
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        x: act.padX
                        width: Math.max(0, parent.width - act.padX * 2)
                        spacing: act.rowGap
                        Rectangle {
                            width: act.chipW; height: act.chipH; radius: height / 2
                            anchors.verticalCenter: parent.verticalCenter
                            color: "transparent"; border.width: Math.max(1, cap.d(1.5)); border.color: act.lit ? cap.rice.primary : C.alpha(cap.rice.fg, 0.34)
                            Text { anchors.centerIn: parent; text: actChipTm.text; color: act.lit ? cap.rice.fg : cap.rice.fgDim; font: actChipTm.font }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - act.chipW - act.rowGap)
                            elide: Text.ElideRight
                            text: actLblTm.text; color: cap.rice.fg; font: actLblTm.font
                        }
                    }
                    MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cap.stage.act(act.index) }
                }
            }
        }
    }
}
