import QtQuick
import Atom
import Rice

// A LensPage's footer: what the focused part is, and the keys (a pad's buttons when it's the one in use; none for the
// pointer). Not while the keys are on the host's top bar (it has its own).
Item {
    id: lf
    required property LensPage page
    property var hints: []                  // [[["A"], "Choose"], ...]
    opacity: page.active ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Tokens.ms(250) } }
    y: page.height - page.cd(30) - height
    height: page.cd(40)
    Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - (keys.visible ? keys.width + lf.page.cd(40) : 0)
        elide: Text.ElideRight
        text: lf.page.focused ? lf.page.focused.desc : ""
        textFormat: Text.StyledText
        color: lf.page.look.fgDim
        font.family: Tokens.font.ui; font.pixelSize: lf.page.cd(15.5)
    }
    Row {
        id: keys
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        spacing: lf.page.cd(24)
        opacity: lf.page.inputMode === "pointer" ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: Tokens.ms(260) } }
        Repeater {
            model: lf.hints
            Row {
                id: hint
                required property var modelData
                spacing: lf.page.cd(9)
                Repeater {
                    model: hint.modelData[0]
                    Rectangle {
                        required property string modelData
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(lf.page.cd(28), glyph.implicitWidth + lf.page.cd(14)); height: lf.page.cd(28)
                        radius: modelData.length === 1 ? height / 2 : lf.page.cd(8)
                        color: "transparent"
                        border.width: lf.page.cd(1.5); border.color: C.alpha(lf.page.look.fg, 0.38)
                        Text { id: glyph; anchors.centerIn: parent; text: parent.modelData; color: lf.page.look.fg; font.family: Tokens.font.ui; font.weight: Font.Bold; font.pixelSize: lf.page.cd(12.5) }
                    }
                }
                Text { anchors.verticalCenter: parent.verticalCenter; text: hint.modelData[1]; color: lf.page.look.fgDim; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: lf.page.cd(15) }
            }
        }
    }
}
