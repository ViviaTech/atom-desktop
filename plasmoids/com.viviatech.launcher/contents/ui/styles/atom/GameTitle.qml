import QtQuick
import QtQuick.Effects
import Atom
import Rice

// The Games page's title: the game's own logo (any shape, all as big to the eye), a line about it, and what the keys do with it. It
// stands on one line that never moves: with the pointer the two buttons only fade out where they are (the game itself is the button
// then), their room stays. A new game's title comes in over the last one's place as soon as its logo is there.
//   game     { key, name, logo, size: [w, h] of it, said: [[words, strong], ...] }; stands: the y of the line
Item {
    id: gt
    required property var stage
    property var game: ({ name: "" })
    property real stands: 0
    property bool acts: true                // the keys are on a game: show what they do
    property bool pad: false                // which ones they are: a controller's (kept as they were while the pointer's in use)
    signal act(int i)
    readonly property var look: stage.look
    readonly property real k: stage.gamesRoom.k
    function d(px) { return px * k }
    width: Math.min(d(620), stage.width * 0.42)
    height: stands - y
    readonly property real buttons: d(50)
    readonly property real over: buttons + d(22)            // (the line about it ends here, from the bottom)
    readonly property real room: Math.max(d(40), stands - stage.topBarBottom - d(16) - over - d(20) - d(26))      // the logo's height at most

    // ------------------------------------------------------------------ the title: two places, one over the other
    property int front: 0
    onGameChanged: say()
    Component.onCompleted: say()
    function say() {
        const f = words.itemAt(front), b = words.itemAt(1 - front)
        if (!f || !b || !game) return
        if (f.of && f.of.key === game.key && f.of.logo === game.logo) { f.of = game; return }
        if (!f.ready || !f.of) { f.of = game; return }      // (that one never showed)
        b.of = game
        if (b.ready && front !== b.index) turn()
    }
    function turn() { front = 1 - front; words.itemAt(front).come() }
    Repeater {
        id: words
        model: 2
        Item {
            id: w
            required property int index
            property var of: null
            readonly property bool on: gt.front === index
            readonly property bool pictured: !!(of && of.logo) && logo.status !== Image.Error
            readonly property bool ready: !!of && (!pictured || logo.status === Image.Ready)
            onReadyChanged: if (ready && !on && of === gt.game) gt.turn()
            function come() { sliding.restart() }
            property real came: 1
            NumberAnimation { id: sliding; target: w; property: "came"; from: 0; to: 1; duration: Tokens.ms(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
            anchors.fill: parent
            opacity: on && ready ? came : 0
            visible: opacity > 0.01
            transform: Translate { x: (1 - w.came) * -gt.d(18) }
            Image {
                id: logo
                visible: w.pictured
                source: w.of ? w.of.logo || "" : ""
                asynchronous: true
                mipmap: true
                // the same area whatever its shape, inside the title's width and height
                readonly property var from: w.of && w.of.size ? w.of.size : [Math.max(1, implicitWidth), Math.max(1, implicitHeight)]
                readonly property real shape: from[0] / Math.max(1, from[1])
                readonly property real tall: Math.min(gt.d(190), gt.room, Math.sqrt(gt.d(1) * gt.d(1) * 62000 / shape), gt.d(400) / shape, gt.width / shape)
                width: tall * shape; height: tall
                anchors.bottom: said.top; anchors.bottomMargin: gt.d(26)
                layer.enabled: w.pictured
                layer.effect: MultiEffect {
                    shadowEnabled: true; autoPaddingEnabled: true
                    shadowColor: Qt.rgba(0, 0, 0, gt.look.light ? 0.6 : 0.45); shadowBlur: 0.6; shadowVerticalOffset: gt.d(2)
                }
            }
            Text {                  // no logo: its name
                visible: !w.pictured
                width: gt.width
                text: w.of ? w.of.name : ""
                color: gt.look.fg
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                lineHeight: 1.02
                fontSizeMode: Text.Fit; minimumPixelSize: Math.round(gt.d(30)); font.pixelSize: Math.round(gt.d(64))
                height: Math.min(gt.room, gt.d(140))
                verticalAlignment: Text.AlignBottom
                font.family: gt.stage.wideFamily; font.variableAxes: gt.stage.wide(122, 680); font.letterSpacing: -gt.d(0.6)
                anchors.bottom: said.top; anchors.bottomMargin: gt.d(22)
            }
            Row {
                id: said
                anchors.bottom: parent.bottom; anchors.bottomMargin: gt.over
                height: gt.d(20)
                spacing: gt.d(12)
                Repeater {
                    model: w.of ? w.of.said || [] : []
                    Row {
                        id: part
                        required property var modelData
                        required property int index
                        spacing: gt.d(12)
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle { visible: part.index > 0; width: gt.d(4); height: width; radius: width / 2; color: gt.look.fgDim; opacity: 0.55; anchors.verticalCenter: parent.verticalCenter }
                        Row {
                            spacing: gt.d(5)
                            Repeater {
                                model: part.modelData
                                Text {
                                    required property var modelData
                                    text: modelData[0]
                                    color: modelData[1] ? gt.look.fg : gt.look.fgDim
                                    font.family: Tokens.font.ui; font.weight: modelData[1] ? Font.DemiBold : Font.Normal; font.pixelSize: gt.d(16.5); font.features: ({ "tnum": 1 })
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------------ what the keys do: here or gone, always in the same place
    Row {
        anchors.bottom: parent.bottom
        height: gt.buttons
        spacing: gt.d(10)
        opacity: gt.acts && gt.stage.keysShown && !Shell.looking ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Tokens.ms(200) } }
        Repeater {
            model: [{ name: gt.game && gt.game.does || "Play", keys: "Enter", pad: "A" }, { name: "Options", keys: "Menu", pad: "X" }]
            Rectangle {
                id: button
                required property var modelData
                required property int index
                readonly property bool first: index === 0
                // (as wide whichever keys are in use: neither moves)
                readonly property color ink: first ? gt.look.primaryInk : gt.look.fg
                TextMetrics { id: a; text: button.modelData.keys; font: glyph.font }
                TextMetrics { id: b; text: button.modelData.pad; font: glyph.font }
                width: Math.ceil(Math.max(a.advanceWidth, b.advanceWidth) + gt.d(14) + gt.d(10) + name.implicitWidth + gt.d(50))
                height: gt.buttons; radius: height / 2
                color: first ? gt.look.primary : C.alpha(gt.look.surfaceLowest, 0.46)
                Accessible.role: Accessible.Button
                Accessible.name: modelData.name
                Accessible.onPressAction: gt.act(index)
                Row {
                    anchors.centerIn: parent
                    spacing: gt.d(10)
                    Rectangle {
                        height: gt.d(26); width: Math.max(height, glyph.implicitWidth + gt.d(14)); radius: height / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: "transparent"; border.width: Math.max(1, gt.d(1.5)); border.color: C.alpha(button.ink, 0.42)
                        Text { id: glyph; anchors.centerIn: parent; text: gt.pad ? button.modelData.pad : button.modelData.keys; color: button.ink; opacity: 0.9
                               font.family: Tokens.font.ui; font.weight: Font.Bold; font.pixelSize: gt.d(12.5) }
                    }
                    Text { id: name; anchors.verticalCenter: parent.verticalCenter; text: button.modelData.name; color: button.ink
                           font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gt.d(17) }
                }
            }
        }
    }
}
