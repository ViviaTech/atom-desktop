// Union's Label, never under 12 px (some pages of KDE's put its 8 pt small font on one), and a quiet second line in the
// grey of Atom's own pages (Desktop Effects dims its descriptions to 0.6, hard to read on glass).
import QtQuick
import AtomSkin 1.0

KdeLabel {
    id: control

    function readable() { if (control.fontInfo.pixelSize < 12) control.font.pixelSize = 12 }
    onFontChanged: readable()
    Component.onCompleted: {
        readable()
        if (opacity >= 0.5 && opacity < 0.75) {
            opacity = 1
            color = Skin.ink2
        }
    }
}
