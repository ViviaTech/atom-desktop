pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Rice
import AtomBar

// The room (the taskbar editor's centre, the lab's Showroom): every screen as it stands on the desk, each with its
// wallpaper and its bars in miniature. The edited screen is lit; its free edges glow as targets (a click moves the
// bar there); another screen's card switches the editor to that screen's bar, its edges move this bar over.
Item {
    id: room
    required property var host                  // the EditorWindow
    readonly property var w: room.host
    anchors.fill: parent

    // the space between the shelves
    readonly property real areaX: room.w.box.x + room.w.sideM + room.w.shelfW + room.w.d(44)
    readonly property real areaW: room.w.box.x + room.w.box.width - room.w.sideM - room.w.shelfW - room.w.d(44) - room.areaX
    readonly property real areaY: room.w.box.y + room.w.d(10)
    readonly property real areaH: Math.min(room.w.d(320), room.w.box.height * 0.56)

    readonly property var screens: Array.prototype.slice.call(Qt.application.screens).filter(s => !!s.name)
                                       .sort((a, b) => a.virtualX - b.virtualX || a.virtualY - b.virtualY)
    readonly property int cards: room.screens.length
    readonly property var box: {
        let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
        for (const s of room.screens) {
            x0 = Math.min(x0, s.virtualX); y0 = Math.min(y0, s.virtualY)
            x1 = Math.max(x1, s.virtualX + s.width); y1 = Math.max(y1, s.virtualY + s.height)
        }
        return room.screens.length ? { x: x0, y: y0, w: x1 - x0, h: y1 - y0 } : { x: 0, y: 0, w: 1, h: 1 }
    }
    readonly property real fit: Math.min(room.areaW / room.box.w, room.areaH / room.box.h)
    readonly property real offX: room.areaX + (room.areaW - room.box.w * room.fit) / 2
    readonly property real offY: room.areaY + (room.areaH - room.box.h * room.fit) / 2

    function barsOn(name) {
        return Bars.list.filter(b => b.screenName === name)
    }
    function activate(i) {
        const s = room.screens[i]
        if (!s || s.name === room.w.screenName)
            return
        const bars = room.barsOn(s.name)
        if (bars.length)
            Editor.edit(bars[0])
    }
    // the edited bar to another edge, or another screen's edge
    function moveTo(screenName, edge) {
        const b = room.w.bar
        if (!b || !b.bridge)
            return
        const v = { location: edge }
        if (screenName !== room.w.screenName) {
            v.screen = screenName
            b.bridge.set(v)
        } else {
            Editor.setWindow(v)
        }
    }

    readonly property real shown: room.w.enter(60, 560)
    opacity: room.shown
    transform: Scale {
        origin.x: room.areaX + room.areaW / 2
        origin.y: room.areaY + room.areaH / 2
        xScale: 0.97 + 0.03 * room.shown
        yScale: 0.97 + 0.03 * room.shown
    }

    // for a screen reader: the card the keys are on
    readonly property string heard: { const c = cardRep.itemAt(room.w.roomIndex); return c ? c.spoken : "" }
    Repeater {
        id: cardRep
        model: room.screens
        delegate: Item {
            id: card
            required property var modelData
            required property int index
            readonly property var scr: card.modelData
            readonly property bool here: card.scr.name === room.w.screenName
            readonly property bool focused: room.w.zone === "room" && room.w.roomIndex === card.index
            readonly property var bars: room.barsOn(card.scr.name)
            readonly property real inset: room.w.d(9)
            x: room.offX + (card.scr.virtualX - room.box.x) * room.fit + card.inset
            y: room.offY + (card.scr.virtualY - room.box.y) * room.fit + card.inset
            width: card.scr.width * room.fit - 2 * card.inset
            height: card.scr.height * room.fit - 2 * card.inset
            RicePalette { id: cardPal; output: card.scr.name }
            Accessible.role: Accessible.Button
            Accessible.name: label.text
            Accessible.description: card.about
            Accessible.onPressAction: card.go()
            readonly property string about: card.here ? "Its taskbar is the one you're editing" : card.bars.length ? "Edit its taskbar" : "No Atom taskbar"
            readonly property string spoken: label.text + ", screen. " + card.about
            function go() {
                room.w.zone = "room"
                room.w.roomIndex = card.index
                room.activate(card.index)
            }
            MouseArea {                   // (under the face: its edges take their own clicks)
                anchors.fill: parent
                cursorShape: card.here || !card.bars.length ? Qt.ArrowCursor : Qt.PointingHandCursor
                onClicked: card.go()
            }

            RectangularShadow {
                anchors.fill: face
                radius: face.radius
                blur: room.w.d(36)
                offset: Qt.vector2d(0, room.w.d(14))
                color: C.alpha("#000000", 0.3)
            }
            RectangularShadow {           // the lit card's glow
                visible: card.here
                anchors.fill: face
                radius: face.radius
                blur: room.w.d(50)
                color: C.alpha(room.w.primary, 0.38)
            }
            Rectangle {
                id: face
                anchors.fill: parent
                radius: room.w.d(12)
                color: cardPal.surfaceLowest
                clip: true
                Image {
                    anchors.fill: parent
                    source: cardPal.thumb ? "file://" + cardPal.thumb : cardPal.wallpaper ? "file://" + cardPal.wallpaper : ""
                    sourceSize: Qt.size(Math.ceil(card.width * 1.5), 0)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    opacity: card.here ? 1 : 0.8
                }
                // its bars, small: one canvas each, redrawn as their islands move
                Repeater {
                    model: card.bars
                    delegate: Canvas {
                        id: mini
                        required property var modelData
                        readonly property var b: mini.modelData
                        anchors.fill: parent
                        readonly property real s: card.width / Math.max(1, card.scr.width)
                        Connections {
                            target: mini.b
                            function onIslandInfoChanged() { mini.requestPaint() }
                            function onOriginChanged() { mini.requestPaint() }
                        }
                        onPaint: {
                            const c = getContext("2d")
                            c.reset()
                            const b = mini.b, s = mini.s
                            if (!b)
                                return
                            for (const id in b.islandInfo) {
                                const i = b.islandInfo[id]
                                let x = (b.origin.x + i.x) * s, y = (b.origin.y + i.y) * s, w = i.w * s, h = i.h * s
                                // the notch runs to the screen's edge
                                if (b.horizontal) { if (b.edgeAtEnd) h = card.height - y; else { h += y; y = 0 } }
                                else { if (b.edgeAtEnd) w = card.width - x; else { w += x; x = 0 } }
                                h = Math.max(h, 2); w = Math.max(w, 2)
                                const r = Math.min(room.w.d(4), w / 2, h / 2)
                                c.beginPath()
                                c.roundedRect(x, y, w, h, r, r)
                                const jewel = i.props && i.props.role === "jewel"
                                c.fillStyle = jewel ? String(cardPal.primary) : String(C.alpha(cardPal.surfaceLowest, 0.9))
                                c.fill()
                                if (!jewel) {
                                    c.lineWidth = 1
                                    c.strokeStyle = String(C.alpha("#ffffff", 0.28))
                                    c.stroke()
                                }
                            }
                        }
                        Component.onCompleted: requestPaint()
                    }
                }
                // edges a bar can go to: the lit card's free ones, any edge of another card under the pointer
                Repeater {
                    model: ["top", "bottom", "left", "right"]
                    delegate: Rectangle {
                        id: target
                        required property string modelData
                        readonly property bool horiz: target.modelData === "top" || target.modelData === "bottom"
                        readonly property bool current: card.here && room.w.bar && room.w.bar.bridge && room.w.bar.bridge.location === target.modelData
                        readonly property bool offered: !target.current && (card.here || cardHover.hovered)
                        readonly property real t: room.w.d(5)
                        readonly property real m: room.w.d(7)
                        Accessible.role: Accessible.Button
                        Accessible.name: "Move the taskbar to the " + target.modelData + (card.here ? "" : " of " + label.text)
                        Accessible.onPressAction: room.moveTo(card.scr.name, target.modelData)
                        x: target.modelData === "left" ? target.m : target.modelData === "right" ? card.width - target.m - target.t : card.width * 0.25
                        y: target.modelData === "top" ? target.m : target.modelData === "bottom" ? card.height - target.m - target.t : card.height * 0.25
                        width: target.horiz ? card.width * 0.5 : target.t
                        height: target.horiz ? target.t : card.height * 0.5
                        radius: target.t / 2
                        visible: target.offered
                        color: C.alpha(room.w.primary, edgeArea.containsMouse ? 0.95 : 0.55)
                        MouseArea {
                            id: edgeArea
                            anchors.fill: parent
                            anchors.margins: -room.w.d(10)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: room.moveTo(card.scr.name, target.modelData)
                        }
                    }
                }
            }
            HoverHandler { id: cardHover }
            // the outline: lit for the edited screen, the lens for the keys' focus
            Rectangle {
                anchors.fill: parent
                anchors.margins: -border.width
                radius: face.radius + border.width
                color: "transparent"
                border.width: card.here || card.focused ? room.w.d(3) : 1
                border.color: card.focused ? room.w.lens : card.here ? C.alpha(room.w.lens, 0.9) : room.w.rim
            }
            // its name
            Rectangle {
                x: room.w.d(12)
                y: room.w.d(10)
                width: label.implicitWidth + room.w.d(18)
                height: label.implicitHeight + room.w.d(10)
                radius: room.w.d(8)
                color: card.here ? room.w.primary : C.alpha(cardPal.surfaceLowest, 0.6)
                Text {
                    id: label
                    anchors.centerIn: parent
                    readonly property var disp: cardPal.values._display || ({})
                    readonly property bool main: card.bars.some(b => b.applet && b.applet.screen === 0)
                    text: (label.disp.label || card.scr.name) + (label.main ? " · main" : "")
                    font.family: room.w.sans
                    font.pixelSize: Math.max(9, room.w.d(12.5))
                    font.weight: Font.DemiBold
                    color: card.here ? cardPal.primaryInk : room.w.ink
                }
            }
            Text {                        // a screen without an Atom bar
                anchors.centerIn: parent
                visible: card.bars.length === 0
                text: "No Atom taskbar"
                font.family: room.w.sans
                font.pixelSize: Math.max(9, room.w.d(13))
                color: C.alpha(room.w.ink, 0.8)
            }
        }
    }

    Rectangle {
        anchors.horizontalCenter: about.horizontalCenter
        anchors.verticalCenter: about.verticalCenter
        anchors.verticalCenterOffset: -room.w.d(2)      // (the room between lines is under each)
        width: about.contentWidth + room.w.d(36)
        height: about.contentHeight + room.w.d(16)
        radius: Math.min(height / 2, room.w.d(22))
        color: room.w.plate
    }
    Text {
        id: about
        x: room.areaX + room.w.d(18)
        width: room.areaW - room.w.d(36)
        y: room.areaY + room.areaH + room.w.d(26)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: room.cards > 1 ? "Every screen, every bar. Pick a screen to edit its taskbar; a lit edge takes this one there.\nNew screens get a taskbar like the main one."
                             : "A lit edge takes the bar there. New screens get a taskbar like this one."
        font.family: room.w.sans
        font.pixelSize: Math.max(10, room.w.d(15))
        lineHeight: 1.35
        color: room.w.ink
    }
}
