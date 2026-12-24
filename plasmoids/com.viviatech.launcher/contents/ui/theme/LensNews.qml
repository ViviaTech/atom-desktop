import QtQuick
import Atom
import Rice

// A LensPage's news: a pill over the footer, for a moment (page.say: applied, editing another screen, an error), or for
// ten seconds with a button (page.sayWith: what was changed, and Undo), which also shows the keys or the controller's
// button that does it, whichever is in use.
Rectangle {
    id: ln
    required property LensPage page
    readonly property var offer: page.news ? null : page.offer
    readonly property bool up: !!page.news || !!offer
    property var last: null                 // (the button stays while the pill fades out)
    onOfferChanged: if (offer) last = offer; else if (page.news) last = null
    readonly property string words: page.news || (offer ? offer.text : "")
    onWordsChanged: Reader.say(ln, words)
    readonly property color ink: page.look.surfaceLowest
    anchors.horizontalCenter: parent.horizontalCenter
    y: page.height - page.d(100) - height - (up ? 0 : page.d(16))
    width: row.width + page.d(last ? 30 : 44); height: page.d(46); radius: page.d(16)
    color: page.look.fg
    opacity: up ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { NumberAnimation { duration: Tokens.ms(300) } }
    Behavior on y { NumberAnimation { duration: Tokens.ms(400); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
    Row {
        id: row
        x: ln.page.d(22)
        anchors.verticalCenter: parent.verticalCenter
        spacing: ln.page.d(18)
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, ln.page.width * 0.6)
            elide: Text.ElideRight
            text: ln.page.news || (ln.last ? ln.last.text : " ")
            color: ln.ink
            font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: ln.page.d(16)
        }
        Rectangle {
            visible: !!ln.last
            anchors.verticalCenter: parent.verticalCenter
            width: act.width + ln.page.d(28); height: ln.page.d(34); radius: ln.page.d(11)
            Accessible.role: Accessible.Button
            Accessible.name: ln.last ? ln.last.act : ""
            Accessible.onPressAction: if (ln.offer) ln.page.takeOffer()
            color: C.alpha(ln.ink, press.containsMouse ? 0.2 : 0.11)
            Behavior on color { ColorAnimation { duration: Tokens.ms(200) } }
            Row {
                id: act
                anchors.centerIn: parent
                spacing: ln.page.d(9)
                Text { anchors.verticalCenter: parent.verticalCenter; text: ln.last ? ln.last.act : ""; color: ln.ink; font.family: Tokens.font.ui; font.weight: Font.Bold; font.pixelSize: ln.page.d(16) }
                Rectangle {
                    visible: ln.page.inputMode !== "pointer"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(height, glyph.implicitWidth + ln.page.d(12)); height: ln.page.d(22)
                    radius: ln.page.padHints ? height / 2 : ln.page.d(6)
                    color: "transparent"
                    border.width: ln.page.d(1.3); border.color: C.alpha(ln.ink, 0.45)
                    Text { id: glyph; anchors.centerIn: parent; text: ln.last ? (ln.page.padHints ? ln.last.keys.pad : ln.last.keys.keys) : ""; color: ln.ink; font.family: Tokens.font.ui; font.weight: Font.Bold; font.pixelSize: ln.page.d(12) }
                }
            }
            MouseArea { id: press; anchors.fill: parent; enabled: !!ln.offer; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ln.page.takeOffer() }
        }
    }
}
