import QtQuick
import Atom
import Rice

// A LensPage's news (page.say): a pill over the footer, for a moment (applied, editing another screen, an error).
Rectangle {
    id: ln
    required property LensPage page
    anchors.horizontalCenter: parent.horizontalCenter
    y: page.height - page.d(100) - height - (page.news ? 0 : page.d(16))
    width: line.width + page.d(44); height: page.d(46); radius: page.d(16)
    color: page.look.fg
    opacity: page.news ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Tokens.ms(300) } }
    Behavior on y { NumberAnimation { duration: Tokens.ms(400); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
    Text { id: line; anchors.centerIn: parent; text: ln.page.news || " "; color: ln.page.look.surfaceLowest; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: ln.page.d(16) }
}
