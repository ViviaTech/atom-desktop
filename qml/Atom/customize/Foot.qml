import QtQuick
import Rice

// The line at the bottom: what's pointed at does this; else what the last change did; else what can be done here. While the keys are
// used, what they do is at the right.
Item {
    id: foot
    required property Ui ui
    property string now: ""                     // what's in hand, and what letting go does
    property string rest: ""                    // what can be done here
    property string said: ""                    // what just happened
    property var keys: []                       // [[key, what it does]]
    height: ui.d(28)
    property bool back: false                   // ... and it can be taken back
    signal undone()
    function say(words, back) { foot.said = String(words || "").replace(/\.\.+$/, "."); foot.back = back === true; if (foot.said) hush.restart() }
    Timer { id: hush; interval: 7000; onTriggered: foot.said = "" }
    Label {
        id: line
        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
        width: Math.min(implicitWidth, foot.width - hints.width - foot.ui.d(30) - (undo.visible ? undo.width + foot.ui.d(12) : 0))
        ui: foot.ui
        size: 15.5
        dim: !foot.now && !foot.said
        text: foot.now || foot.said || foot.ui.line || foot.rest
        Accessible.role: Accessible.StaticText
        Accessible.name: text
    }
    PushChip {                                  // (beside what was just done)
        id: undo
        visible: foot.back && !foot.now && foot.said !== ""
        anchors { left: line.right; leftMargin: foot.ui.d(12); verticalCenter: parent.verticalCenter }
        ui: foot.ui; high: 32; symbol: 18; icon: "undo"; text: "Undo"; line: foot.said
        onPressed: { foot.said = ""; foot.undone() }
    }
    Row {
        id: hints
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: foot.ui.d(18)
        opacity: foot.ui.keyed ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.base } }
        Repeater {
            model: foot.keys
            Row {
                id: hint
                required property var modelData
                spacing: foot.ui.d(7)
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(height, cap.implicitWidth + foot.ui.d(14)); height: foot.ui.d(26); radius: foot.ui.d(7)
                    color: foot.ui.g2
                    Label { id: cap; anchors.centerIn: parent; ui: foot.ui; size: 13.5; weight: Font.DemiBold; text: hint.modelData[0] }
                }
                Label { anchors.verticalCenter: parent.verticalCenter; ui: foot.ui; dim: true; size: 14.5; text: hint.modelData[1] }
            }
        }
    }
}
