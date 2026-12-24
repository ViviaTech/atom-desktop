import QtQuick
import QtQuick.Effects
import Rice

// One answer of the deck: its picture, its name under it. The lit one is at its full size in a ring; the others stand back.
// Everything it does on being lit is a transform, so the pictures (each a material's shader) aren't drawn again.
Item {
    id: an
    required property var deck              // LookDeck
    required property int index
    required property int modelIndex
    readonly property var a: deck.answers[modelIndex] || ({})
    readonly property bool lit: deck.litIndex === modelIndex
    readonly property bool used: deck.usedId === a.id
    property real rest: 0.76                // how big it is while another is lit
    readonly property real k: rest + (1 - rest) * p
    property real p: lit ? 1 : 0
    Behavior on p { NumberAnimation { duration: Tokens.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
    default property alias picture: pic.data
    property real picW: 190
    property real picH: 150
    width: picW * k
    height: parent ? parent.height : 0
    z: lit ? 1 : 0
    Accessible.role: Accessible.RadioButton
    Accessible.name: a.name || ""
    Accessible.description: a.line || ""
    Accessible.checked: used
    Accessible.onPressAction: deck.pick(modelIndex)

    Item {
        id: frame
        anchors.horizontalCenter: parent.horizontalCenter
        y: (an.picH - height) / 2 + an.deck.d(3)
        width: an.picW * an.k; height: an.picH * an.k
        RectangularShadow {
            anchors.fill: parent
            visible: an.p > 0.01
            radius: an.deck.d(16) * an.k
            blur: an.deck.d(26)
            color: C.alpha(an.deck.lens, 0.3 * an.p)
        }
        Item {
            id: pic
            width: an.picW; height: an.picH
            scale: an.k
            transformOrigin: Item.TopLeft
            opacity: an.lit ? 1 : hover.hovered ? 1 : 0.86
            Behavior on opacity { NumberAnimation { duration: Tokens.ms(180) } }
        }
        Rectangle {
            anchors.fill: parent
            anchors.margins: -an.deck.d(3)
            radius: an.deck.d(16) * an.k + an.deck.d(3)
            color: "transparent"
            border.width: Math.max(2, an.deck.d(3))
            border.color: an.deck.lens
            opacity: an.p
        }
    }
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: frame.y + frame.height + an.deck.d(14)
        spacing: an.deck.d(6)
        Text {
            visible: an.used && !an.lit
            anchors.verticalCenter: parent.verticalCenter
            text: "check"
            font.family: Tokens.font.icons; font.pixelSize: an.deck.d(17)
            color: an.deck.lens
        }
        Text {
            width: Math.min(implicitWidth, an.picW * an.k + an.deck.d(an.a.wide ? 26 : 8))
            text: an.a.name || ""
            elide: Text.ElideRight
            font.family: an.deck.sans; font.pixelSize: an.deck.d(16); font.weight: Font.DemiBold
            color: an.lit ? an.deck.ink : an.deck.ink2
        }
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: an.deck.pick(an.modelIndex) }
}
