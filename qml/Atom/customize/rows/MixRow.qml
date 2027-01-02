import QtQuick
import Atom
import Rice
import ".."
import "../../panels/parts"

// A colour of your own for the setting at `path`: how it looks, the sliders it's made on, and its code.
SettingRow {
    id: row
    readonly property var shownPal: row.host.shownPal || row.ui.pal
    readonly property color shown: String(row.is || "")[0] === "#" ? row.is : row.is && row.is !== "auto" ? Prefs.tintColor(row.is, row.shownPal) : row.shownPal.primary
    readonly property color over: C.contrast("#101014", row.shown) >= C.contrast("#ffffff", row.shown) ? (C.contrast("#101014", row.shown) >= 4.5 ? "#101014" : "#000000") : "#ffffff"
    Rectangle {
        id: sample
        width: row.width; height: row.ui.d(120)
        radius: row.ui.d(22)
        color: row.shown
        border { width: 1; color: row.ui.rim }
        Label { x: row.ui.d(20); anchors { bottom: parent.bottom; bottomMargin: row.ui.d(16) } ui: row.ui; wide: true; size: 40; weight: 700; text: Region.time(new Date()); color: row.over }
        Label { anchors { right: parent.right; bottom: parent.bottom; margins: row.ui.d(18) } ui: row.ui; weight: Font.DemiBold; text: row.option.name || "Your own"; color: row.over }
    }
    ColourMix { id: mix; y: sample.height + row.ui.d(20); width: row.width; ui: row.ui; shown: row.shown; onMade: hex => row.give(hex) }
    Label { id: name; y: mix.y + mix.height + row.ui.d(18); height: row.ui.d(28); ui: row.ui; weight: Font.DemiBold; text: "As a code" }
    Field {
        y: name.y + name.height
        width: row.width
        pal: row.ui.pal; ui: row.ui.k * 1.15
        label: "Its code"
        placeholder: "#c9587a"
        readonly property string is: C.hex(row.shown)
        onIsChanged: if (!typing) text = is
        Component.onCompleted: text = is
        onEntered: { const v = text.trim().toLowerCase().replace(/^#?/, "#"); if (/^#[0-9a-f]{6}$/.test(v)) row.give(v); else text = is }
        onCancelled: text = is
    }
}
