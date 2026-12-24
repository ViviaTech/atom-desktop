import QtQuick
import QtQuick.Layouts
import Rice

// What a running copy (or any job) is doing, on its card and in the notifications' list: what and where to, how far and how
// long still, its bar, and Pause and Stop. Over: done, or what went wrong. `asked` says what was pressed (Notify.jobAct).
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
    function u(n) { return Math.round(n * ui) }
    spacing: u(2)

    RowLayout {
        Layout.fillWidth: true
        spacing: jl.u(5)
        Text {      // (a long file name gives way in its middle: its end says what it is)
            Layout.fillWidth: true
            Layout.maximumWidth: Math.ceil(implicitWidth)
            text: jl.says.name
            elide: Text.ElideMiddle
            color: jl.pal.fg
            font.family: Tokens.font.ui
            font.weight: Font.DemiBold
            font.pixelSize: jl.u(14)
        }
        Text {
            visible: text !== ""
            Layout.maximumWidth: jl.width * 0.5
            text: jl.says.to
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
        text: jl.says.sub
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
                width: Math.max(parent.height, parent.width * Math.max(0, Math.min(1, jl.percent / 100)))
                height: parent.height
                radius: height / 2
                color: jl.paused ? C.alpha(jl.pal.fg, 0.45) : jl.pal.primary
                Behavior on width { NumberAnimation { duration: Tokens.base } }
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
            }
        }
        IconPush { pal: jl.pal; ui: jl.ui; visible: jl.canPause; icon: jl.paused ? "play_arrow" : "pause"; label: jl.paused ? "Go on" : "Pause"; onClicked: jl.asked(jl.paused ? "resume" : "pause") }
        IconPush { pal: jl.pal; ui: jl.ui; visible: jl.canStop; icon: "stop"; label: "Stop"; onClicked: jl.asked("stop") }
    }
}
