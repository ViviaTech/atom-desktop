import QtQuick
import org.kde.kirigami as Kirigami

// A thing's sign: its symbol from Atom's icon font, else its icon from the icon theme.
Item {
    id: glyph
    required property Ui ui
    property string symbol: ""
    property string icon: ""
    property real size: 21
    property color color: ui.ink
    implicitWidth: ui.d(size); implicitHeight: implicitWidth
    Sym { anchors.centerIn: parent; visible: glyph.symbol !== ""; ui: glyph.ui; size: glyph.size; text: glyph.symbol; color: glyph.color }
    Kirigami.Icon {
        anchors.fill: parent
        visible: glyph.symbol === ""
        source: visible ? glyph.icon || "application-x-plasma" : ""
        Kirigami.Theme.inherit: false           // (icons of one colour take their ink from here)
        Kirigami.Theme.textColor: glyph.color
    }
}
