// Kirigami's TitleSubtitle (the two lines of a list's row) with a second line that reads like Atom's own pages': the
// same grey, and never under 12 px (KDE's small font is 8 pt).
import QtQuick
import org.kde.kirigami.platform as Platform
import AtomSkin 1.0

KdeTitleSubtitle {
    id: root

    subtitleColor: selected ? Platform.Theme.highlightedTextColor
        : enabled ? (Skin.ink2 ?? "#a9b1d6") : Platform.Theme.disabledTextColor
    subtitleFont: Qt.font({ family: Platform.Theme.smallFont.family, pixelSize: Math.max(12, small.fontInfo.pixelSize) })

    Text { id: small; visible: false; font: Platform.Theme.smallFont }
}
