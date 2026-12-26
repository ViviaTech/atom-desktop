import QtQuick
import Atom
import Rice

// A pill on a page of the lens: a filter, a tool, a choice. Glass when it's not chosen, solid ink when it is (the
// launcher's language for "this one"); an icon, a count.
Focusable {
    id: chip
    property string text: ""
    property string icon: ""
    property string count: ""
    property bool chosen: false
    act: Words.use(chosen)
    spoken: text
    Accessible.role: chosen ? Accessible.RadioButton : Accessible.Button
    Accessible.checked: chosen
    readonly property var lk: host.look
    width: row.width + host.d(38)
    height: host.d(46)
    lensRadius: height / 2
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: chip.chosen ? chip.lk.fg : chip.hovered ? C.alpha(chip.lk.surfaceHigh, 0.75) : C.alpha(chip.lk.surfaceHigh, 0.52)
        Behavior on color { ColorAnimation { duration: Tokens.ms(220) } }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: chip.host.d(10)
        Text {
            visible: chip.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: chip.icon
            color: chip.chosen ? chip.lk.surfaceLowest : chip.lk.fg
            font.family: Tokens.font.icons; font.pixelSize: chip.host.d(21)
        }
        Text {
            visible: chip.text !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: chip.text
            color: chip.chosen ? chip.lk.surfaceLowest : chip.lk.fg
            font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: chip.host.d(16)
        }
        Text {
            visible: chip.count !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: chip.count
            color: chip.chosen ? C.alpha(chip.lk.surfaceLowest, 0.6) : chip.lk.fgDim
            font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: chip.host.d(14)
        }
    }
}
