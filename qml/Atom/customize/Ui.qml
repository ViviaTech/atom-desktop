import QtQuick
import Atom
import Rice

// What every part of the Customize page is drawn with: the palette, the inks and fills made from it, the page's scale and its fonts;
// and what the pointer or the keys are on, whose line stands at the bottom of the page.
QtObject {
    id: ui
    required property RicePalette pal
    property real k: 1                          // the page's scale: it's drawn on 2226 x 1252
    function d(n) { return Math.round(n * ui.k) }
    // Its own speed (Motion's "This page"), apart from the desk's, which would make a different page of it; still when the desk is
    readonly property real pace: Tokens.speed > 0 ? Prefs.get("motion.page") : 0
    function ms(n) { return ui.pace > 0 ? Math.round(n / ui.pace) : 0 }

    readonly property bool light: ui.pal.light
    readonly property color ink: ui.pal.fg
    readonly property color dim: ui.pal.fgDim
    readonly property color g1: C.alpha(ui.ink, 0.07)       // what can be pressed, at rest
    readonly property color g2: C.alpha(ui.ink, 0.13)       // ... pointed at
    readonly property color g3: C.alpha(ui.ink, 0.2)        // ... on
    readonly property color rim: C.alpha(ui.ink, 0.12)
    readonly property color lens: ui.light ? C.mix(ui.pal.primary, ui.ink, 0.3) : C.mix(ui.ink, ui.pal.primary, 0.14)      // what's chosen
    readonly property color lensInk: ui.pal.surfaceLowest
    readonly property color plate: C.alpha(ui.pal.surfaceLowest, 0.92)

    property FontLoader hubot: FontLoader { source: "../../../plasmoids/com.viviatech.launcher/contents/fonts/HubotSans.ttf" }
    readonly property string wide: ui.hubot.name

    // ---- what's pointed at, or has the keys: a Press ----
    property Item over: null
    property Item focused: null
    property bool keyed: false                  // the keys are in use, not the pointer
    signal asked(Item on)                       // the right button on it, the Menu key
    readonly property string line: { const it = ui.keyed ? ui.focused : ui.over; return it ? it.line || "" : "" }
}
