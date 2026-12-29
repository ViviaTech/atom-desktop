import QtQuick
import "Color.js" as C

// This screen's wallpaper palette (~/.local/state/rice/palette-<output>.json, written by rice.py),
// for every rice widget. Until it has loaded, and for keys a palette lacks, it answers with one
// shared set of dark Tokyo Night colours (Tokens.fallback), so all widgets agree at login.
//
//   RicePalette { id: pal; output: Screen.name }   then pal.primary, pal.col("teal"), pal.uiScale
//
// The colours and their fade are the screen's, shared by everything on it (PaletteHub, PaletteScreen); a palette's own are what it makes
// of them for the ground it stands on (`ground`, `muted`, `fgSmall`, inkOn()), and all of it where its values are `given`.
Item {
    id: rp
    visible: false

    property string output: ""                  // the widget's Screen.name
    property var values: src ? src.pal.values : ({})       // the raw palette JSON
    property bool given: false                  // values given from outside (a preview): no file, no shell, a fade of its own
    // Somebody can see it: its owner says so (a window: while it's up). On an Atom Bar the slot does, by itself. What can't be seen leaves
    // a fade out and has the new colours when it's over; coming into sight in the middle of one, it joins it where it is.
    property bool live: !slot || slot.seen !== false
    readonly property bool loaded: values.primary !== undefined
    readonly property real uiScale: values._scale || 1          // rice settings bar_scale
    readonly property real topScale: values._topScale || 1      // rice settings top_scale
    readonly property string wallpaper: values._wallpaper || ""
    readonly property string thumb: values._thumb || ""
    // the wallpaper's character (palette v2): neon / soft / light / void / graphite
    readonly property string mood: values._mood || "soft"
    readonly property bool light: values._scheme === "light"
    readonly property real glow: values._glow ?? 0.7       // how much things glow: 1 neon .. 0.35 void
    readonly property color edge: values._edge || "#ffffff" // hairlines and sheens

    function col(name) { return values[name] ?? Tokens.fallback[name] ?? "#ff00ff" }

    // The usual roles, as colours. They glide to a new wallpaper's colours instead of snapping (not at
    // the first load: widgets start in their screen's colours). primaryInk (text on the primary) snaps with them. It's
    // not named onPrimary: beside `primary`, QML takes that for a signal handler and it stays black (until 2026-12-22).
    // The fade is the screen's (`ink`): only a palette with given values has one of its own, and one that goes over to another screen.
    readonly property var ink: !src ? null : live ? src.pal : src.still
    property bool glide: false
    readonly property bool fades: glide && (given || moving)
    onLoadedChanged: if (loaded) Qt.callLater(() => { if (rp) rp.glide = true })      // (gone by then: a screen unplugged)
    property color surfaceLowest: ink ? ink.surfaceLowest : col("surface_lowest")
    property color surface: ink ? ink.surface : col("surface")
    property color surfaceLow: ink ? ink.surfaceLow : col("surface_low")
    property color surfaceContainer: ink ? ink.surfaceContainer : col("surface_container")
    property color surfaceHigh: ink ? ink.surfaceHigh : col("surface_high")
    property color surfaceHighest: ink ? ink.surfaceHighest : col("surface_highest")
    property color outline: ink ? ink.outline : col("outline")
    property color outlineVariant: ink ? ink.outlineVariant : col("outline_variant")
    property color muted: inkOn(ink ? ink.muted : col("muted"), 3)
    property color fg: ink ? ink.fg : col("on_surface")
    property color fgDim: ink ? ink.fgDim : col("on_surface_variant")
    // the small words that say how something is (Off, Connected, Speakers)
    property color fgSmall: inkOn(fgDim, 4.5)
    // What the text lies on at its worst, where a surface knows it (see-through glass over a bright window: Atom Prefs.ground):
    // the palest inks then go toward the text's own colour until they read there. null: the palette's own surfaces.
    // `on`: another ground than the window's own (a card with one of its own).
    property var ground: null
    function inkOn(c, want, on) {
        const g = on || ground
        if (!g) return c
        for (let k = 0; k < 1; k += 0.1) { const m = C.mix(c, fg, k); if (C.contrast(m, g) >= want) return m }
        return fg
    }
    property color primary: ink ? ink.primary : col("primary")
    property color primaryInk: col("on_primary")
    property color secondary: ink ? ink.secondary : col("secondary")
    property color tertiary: ink ? ink.tertiary : col("tertiary")
    // Status hues (and the candy accents) are pulled a little toward this screen's primary, so a
    // green "on track" or a red warning still reads as itself but belongs to the wallpaper. col()
    // still answers with the raw palette.
    readonly property real harmony: 0.10
    // on a light screen the hues (made for dark backgrounds and terminals) are deepened so they read on frost
    function tuned(name) {
        const c = C.rgb(C.mix(col(name), col("primary"), harmony))
        return values._scheme === "light" ? Qt.hsla(c.hslHue, Math.min(1, c.hslSaturation * 1.15), Math.min(c.hslLightness, 0.40), 1) : c
    }
    property color red: ink ? ink.red : tuned("red")
    property color orange: ink ? ink.orange : tuned("orange")
    property color yellow: ink ? ink.yellow : tuned("yellow")
    property color green: ink ? ink.green : tuned("green")
    property color teal: ink ? ink.teal : tuned("teal")
    property color cyan: ink ? ink.cyan : tuned("cyan")
    property color blue: ink ? ink.blue : tuned("blue")
    property color magenta: ink ? ink.magenta : tuned("magenta")
    // what a state means, for chips, meters and alerts
    readonly property color ok: values.ok ? col("ok") : green
    readonly property color warn: values.warn ? col("warn") : yellow
    readonly property color bad: values.bad ? col("bad") : red
    Behavior on surfaceLowest { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surface { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surfaceLow { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surfaceContainer { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surfaceHigh { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surfaceHighest { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on outline { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on outlineVariant { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on muted { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on fg { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on fgDim { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on primary { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on secondary { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on tertiary { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on red { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on orange { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on yellow { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on green { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on teal { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on cyan { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on blue { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on magenta { enabled: rp.fades; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }

    // the same colours as they'll be when a fade is over, by name (PaletteScreen keeps them for what isn't in sight)
    function aims() {
        const out = {}
        for (const k in aim) out[k] = Qt.color(col(aim[k]))
        for (const k of ["red", "orange", "yellow", "green", "teal", "cyan", "blue", "magenta"]) out[k] = tuned(k)
        return out
    }
    readonly property var aim: ({ surfaceLowest: "surface_lowest", surface: "surface", surfaceLow: "surface_low", surfaceContainer: "surface_container", surfaceHigh: "surface_high", surfaceHighest: "surface_highest", outline: "outline", outlineVariant: "outline_variant",
                                  muted: "muted", fg: "on_surface", fgDim: "on_surface_variant", primary: "primary", secondary: "secondary", tertiary: "tertiary" })

    // ---- the screen it reads (PaletteHub). Another one's colours are taken once they're there, and glided to
    // (Items to QML: a PaletteScreen has a RicePalette, so the type can't be named here)
    property Item src: null
    property Item next: null
    property bool moving: false
    Timer { id: moved; interval: Tokens.ms(700); onTriggered: rp.moving = false }
    function join() {
        const at = next || src
        if (given ? !at : at && at.output === output) return
        const s = given ? null : PaletteHub.join(output)
        if (next) { PaletteHub.leave(next); next = null }
        if (s && src && src.loaded && !s.loaded) next = s
        else turn(s)
    }
    function turn(s) {
        const was = src
        if (s && was && s !== was && glide && live) { moving = true; moved.restart() }
        src = s
        if (was) PaletteHub.leave(was)
    }
    Connections {
        target: rp.next
        function onLoadedChanged() { const s = rp.next; rp.next = null; rp.turn(s) }
    }
    // (not before everything around it is made: a binding that asks for `output` and `values` would have both change while it's worked out)
    property bool complete: false
    onOutputChanged: if (complete) join()
    onGivenChanged: if (complete) join()
    Component.onCompleted: { complete = true; join() }
    Component.onDestruction: { for (const s of [src, next]) if (s && PaletteHub) PaletteHub.leave(s) }

    // its place on an Atom Bar (AtomBar AppletSlot, as BarContext finds it)
    readonly property Item slot: {
        if (given) return null
        for (let p = rp.parent; p; p = p.parent) if (p.atomBarSlot === true) return p
        return null
    }
}
