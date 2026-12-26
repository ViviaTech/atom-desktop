import QtQuick
import Atom
import Rice

// What the pointer has picked up, under it: { kind, id, name, icon, symbol, bare: it's seen moving itself }. The one it was taken from is asked all along where it would
// go: `taker` has lifted(what), over(what, at): what letting go there does, in words, drop(what, at) and back(what), `at` in the
// window's coordinates. With the keys (KeyHand.qml) it goes step by step: step(what, dx, dy, fine) instead of over(), and a drop(what, null); the pointer takes it over where
// the taker says so: takes(at).
Item {
    id: carry
    required property Ui ui
    property var held: null
    property Item taker: null
    property point at: Qt.point(0, 0)
    property string says: ""
    property bool stepping: false               // with the keys
    property bool loose: false                  // it goes with the pointer without being held down: a click leaves it
    function lift(what, taker, at) { if (carry.held) return; carry.stepping = false; carry.held = what; carry.taker = taker; taker.lifted(what); carry.move(at) }
    function move(at) { if (!carry.held) return; carry.at = at; carry.says = carry.taker.over(carry.held, at) || "" }
    function drop(at) { if (!carry.held) return; const h = carry.held; carry.held = null; carry.stepping = false; carry.taker.drop(h, at) }
    function cancel() { if (!carry.held) return false; const h = carry.held; carry.held = null; carry.stepping = false; carry.taker.back(h); return true }
    function take(what, taker) { if (carry.held) return; carry.held = what; carry.stepping = true; carry.taker = taker; taker.lifted(what); carry.step(0, 0, false) }
    function step(dx, dy, fine) { if (carry.held && carry.stepping) carry.says = carry.taker.step(carry.held, dx, dy, fine) || "" }
    function put() { carry.drop(null) }
    MouseArea {
        anchors.fill: parent
        enabled: !!carry.held && (carry.stepping || carry.loose)
        visible: enabled
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.ClosedHandCursor
        onPositionChanged: event => { if (carry.stepping && carry.taker.takes(Qt.point(event.x, event.y))) { carry.loose = true; carry.stepping = false } if (!carry.stepping) carry.move(Qt.point(event.x, event.y)) }
        onClicked: event => { if (event.button === Qt.RightButton) carry.cancel(); else if (carry.stepping) carry.put(); else carry.drop(Qt.point(event.x, event.y)) }
    }

    property var last: ({ name: "" })
    onHeldChanged: { if (!carry.held) carry.loose = false; else if (!carry.held.bare) carry.last = carry.held }
    Rectangle {
        x: carry.at.x - carry.ui.d(24); y: carry.at.y - height - carry.ui.d(10)
        width: row.width + carry.ui.d(30); height: carry.ui.d(46)
        radius: height / 2
        color: C.mix(carry.ui.pal.surfaceLowest, carry.ui.ink, 0.12)
        border { width: 1; color: carry.ui.rim }
        opacity: carry.held && !carry.held.bare && !carry.stepping ? 1 : 0
        scale: carry.held ? 1 : 0.8
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
        Behavior on scale { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
        Row {
            id: row
            anchors.centerIn: parent
            spacing: carry.ui.d(9)
            Glyph { anchors.verticalCenter: parent.verticalCenter; ui: carry.ui; symbol: carry.last.symbol || ""; icon: carry.last.icon || "" }
            Label { anchors.verticalCenter: parent.verticalCenter; ui: carry.ui; weight: Font.DemiBold; text: carry.last.name }
        }
    }
}
