import QtQuick
import QtQuick.Layouts
import Rice

// What a running copy (or any job) is doing, on its card and in the notifications' list: what and where to, how far and how
// long still, its bar, and Pause and Stop. Over: done, or what went wrong. `asked` says what was pressed (Notify.jobAct).
//
// A copy says how far it is many times a second, and this is in a window as large as the screen: drawn at every word of it, with a line
// that glides from each value to the next, the whole screen was drawn anew at its full rate for as long as it ran. So the words and the
// line are renewed four times a second at most (`shown`), and the line glides only over a big step. Its start and end, a pause and a
// failure show at once.
ColumnLayout {
    id: jl
    required property RicePalette pal
    property real ui: 1
    property var says: ({ name: "", to: "", sub: "" })      // Notify.jobText
    property real percent: 0
    property bool over: false
    property bool failed: false
    property bool paused: false
    property bool canPause: false
    property bool canStop: false
    property color dim: pal.fgSmall
    signal asked(string what)

    property var shown: ({ name: "", to: "", sub: "" })     // `says` and `percent` as they were last renewed
    property real reached: 0
    property bool leaps: false                              // from the one before, it's a step worth gliding over
    property bool drawn: false                              // (it begins where the job is)
    Component.onCompleted: { renew(); drawn = true }
    readonly property int beat: 250                         // ms
    readonly property string turn: [over, failed, paused, percent <= 0, percent >= 100].join("|")
    onTurnChanged: Qt.callLater(jl.now)                     // (its words change with it, a moment before or after)
    function now() { if (jl) renew() }
    onSaysChanged: tell()
    onPercentChanged: tell()
    function tell() { if (!pace.running) renew(); else pace.owed = true }
    function renew() {
        const p = Math.max(0, Math.min(100, percent))
        leaps = drawn && Math.abs(p - reached) >= 8
        reached = p
        shown = says
        pace.owed = false
        pace.restart()
    }
    Timer {
        id: pace
        property bool owed: false
        interval: jl.beat
        onTriggered: if (owed) jl.renew()
    }
    function u(n) { return Math.round(n * ui) }
    spacing: u(2)

    RowLayout {
        Layout.fillWidth: true
        spacing: jl.u(5)
        Text {      // (a long file name gives way in its middle: its end says what it is)
            Layout.fillWidth: true
            Layout.maximumWidth: Math.ceil(implicitWidth)
            text: jl.shown.name
            elide: Text.ElideMiddle
            color: jl.pal.fg
            font.family: Tokens.font.ui
            font.weight: Font.DemiBold
            font.pixelSize: jl.u(14)
        }
        Text {
            visible: text !== ""
            Layout.maximumWidth: jl.width * 0.5
            text: jl.shown.to
            elide: Text.ElideRight
            color: jl.dim
            font.family: Tokens.font.ui
            font.pixelSize: jl.u(13)
        }
        Item { Layout.fillWidth: true; Layout.preferredWidth: 0 }
    }
    Text {
        Layout.fillWidth: true
        visible: text !== ""
        text: jl.shown.sub
        wrapMode: jl.over ? Text.Wrap : Text.NoWrap
        maximumLineCount: jl.over ? 3 : 1
        elide: Text.ElideRight
        color: jl.failed ? jl.pal.inkOn(jl.pal.bad, 4.5) : jl.dim
        font.family: Tokens.font.ui
        font.pixelSize: jl.u(12.5)
        font.features: { "tnum": 1 }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: !jl.over
        spacing: jl.u(8)
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: jl.u(6)
            radius: height / 2
            color: C.alpha(jl.pal.fg, 0.12)
            Rectangle {
                width: Math.max(parent.height, parent.width * jl.reached / 100)
                height: parent.height
                radius: height / 2
                color: jl.paused ? C.alpha(jl.pal.fg, 0.45) : jl.pal.primary
                Behavior on width { enabled: jl.leaps; NumberAnimation { duration: Tokens.base } }
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
        }
        IconPush { pal: jl.pal; ui: jl.ui; visible: jl.canPause; icon: jl.paused ? "play_arrow" : "pause"; label: jl.paused ? "Go on" : "Pause"; onClicked: jl.asked(jl.paused ? "resume" : "pause") }
        IconPush { pal: jl.pal; ui: jl.ui; visible: jl.canStop; icon: "stop"; label: "Stop"; onClicked: jl.asked("stop") }
    }
}
