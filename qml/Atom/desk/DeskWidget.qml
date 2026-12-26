import QtQuick
import Rice

// What every widget of the desktop starts from (docs/ADDONS.md, "On the desktop"; Atom's own are in
// plasmoids/com.viviatech.desk/contents/ui/widgets). It fills its place, which atom/desk found in the wallpaper or somebody chose,
// and is handed what's under "given". What it's drawn in is worked out for it: `ink` reads there, `u` is a design pixel (1 on a
// 2226x1252 screen, times its size). Everything else about being on the desktop is done around it (WidgetView.qml): the shade or the
// glass behind it, its shadow, what's near in the picture in front of it, the figures on it, coming and going.
//
//   DeskWidget {
//       Text { text: desk.weather.now.temp + "°"; color: ink; font.pixelSize: 40 * u }
//   }
Item {
    id: self
    // ---- given
    property var desk: null             // the desktop: { pal (its colours), now (by the minute), weather, player, theme, screen: { name, w, h } }
    property var options: ({})          // its own options as they're set, by their ids
    property var at: ({})               // how it stands: align, ink, back, u (atom/desk/show.py)
    property bool hovered: false        // the pointer is on one of `touch`
    property bool still: false          // a picture of it: everything in its place at once
    property bool awake: true           // it can be seen: what costs anything waits for that
    property bool brief: false          // it's a line of the clock's: nothing of it shows but `line`
    property string aside: ""           // (a clock) what the others have to say in a line of its

    // ---- worked out
    readonly property var pal: desk ? desk.pal : null
    readonly property real u: Number(at.u) || 1
    readonly property bool toRight: at.align === "right"
    readonly property real lean: toRight ? 1 : at.align === "center" ? 0.5 : 0         // x: (width - row.width) * lean
    readonly property int side: toRight ? Text.AlignRight : lean ? Text.AlignHCenter : Text.AlignLeft
    readonly property bool glassy: at.back === "glass"
    readonly property bool dark: glassy ? !!pal && pal.light : at.ink === "dark"
    readonly property color ink: glassy && pal ? pal.fg : dark ? Tokens.neutral.dark : Tokens.neutral.light
    readonly property color inkDim: C.alpha(ink, 0.76)
    readonly property color accent: !pal ? ink : glassy ? pal.primary : dark ? C.mix(pal.primary, "#000000", 0.3) : C.mix(pal.primary, "#ffffff", 0.08)

    // ---- what it says of itself
    property bool shown: true                   // there's something to show (false: it fades away, and stays on the list)
    property string line: ""                    // what it says in one line (`brief`: its addon.json)
    property list<Item> touch                   // what takes the pointer; every other click goes to the desktop
    property list<Item> words                   // what a shade follows: its rows of text (none said: all of it)
    property real inset: 0                      // how far in from its edges they keep
    property bool shadow: true                  // a soft one under everything, where there's no glass
    property rect plate: Qt.rect(0, 0, width, height)           // what a plate of glass goes round
    property real cutFrom: 0                    // what's near in the picture may cover it from here down
    property var perches: [Qt.rect(0, 0, width, height)]        // what a figure can sit on: a rectangle's top edge, one figure each, then on shares of them
    property rect bounds: Qt.rect(0, 0, width, height)          // where it draws. Never bound to something that moves
    property real textSize: Math.max(10, 14 * u)                // of its words (what a figure says is as large)

    // ---- what the figures on it have to say: the one that matters most, { text, color, wrap, onClick }, or null
    property bool speaks: false                 // it shows `notice` (a clock does)
    readonly property var notice: {
        let best = null
        for (const k in said) {
            const n = said[k]
            if (n && n.active !== false && n.text && (!best || (Number(n.priority) || 0) > (Number(best.priority) || 0))) best = n
        }
        return best
    }
    property var said: ({})
    function say(id, what) { said = Object.assign({}, said, { [id]: what }) }
    function hush(id) {
        if (!(id in said)) return
        const rest = Object.assign({}, said)
        delete rest[id]
        said = rest
    }
    // does a figure here see to that itself ("updates")? A message about it needn't say it again
    function sees(to) { return Object.keys(said).some(k => said[k] && (said[k].sees || []).indexOf(to) >= 0) }
}
