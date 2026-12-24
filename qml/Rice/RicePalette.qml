import QtQuick
import QtCore
import org.kde.kirigami as Kirigami
import "Color.js" as C

// This screen's wallpaper palette (~/.local/state/rice/palette-<output>.json, written by rice.py),
// for every rice widget. Until it has loaded, and for keys a palette lacks, it answers with one
// shared set of dark Tokyo Night colours (Tokens.fallback), so all widgets agree at login.
//
//   RicePalette { id: pal; output: Screen.name }   then pal.primary, pal.col("teal"), pal.uiScale
Item {
    id: rp
    visible: false

    property string output: ""                  // the widget's Screen.name
    property var values: ({})                   // the raw palette JSON
    property bool given: false                  // values given from outside (a preview): no file, no shell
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
    property bool glide: false
    onLoadedChanged: if (loaded) Qt.callLater(() => { if (rp) rp.glide = true })      // (gone by then: a screen unplugged)
    property color surfaceLowest: col("surface_lowest")
    property color surface: col("surface")
    property color surfaceLow: col("surface_low")
    property color surfaceContainer: col("surface_container")
    property color surfaceHigh: col("surface_high")
    property color surfaceHighest: col("surface_highest")
    property color outline: col("outline")
    property color outlineVariant: col("outline_variant")
    property color muted: inkOn(col("muted"), 3)
    property color fg: col("on_surface")
    property color fgDim: col("on_surface_variant")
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
    property color primary: col("primary")
    property color primaryInk: col("on_primary")
    property color secondary: col("secondary")
    property color tertiary: col("tertiary")
    // Status hues (and the candy accents) are pulled a little toward this screen's primary, so a
    // green "on track" or a red warning still reads as itself but belongs to the wallpaper. col()
    // still answers with the raw palette.
    readonly property real harmony: 0.10
    // on a light screen the hues (made for dark backgrounds and terminals) are deepened so they read on frost
    function tuned(name) {
        const c = C.rgb(C.mix(col(name), col("primary"), harmony))
        return light ? Qt.hsla(c.hslHue, Math.min(1, c.hslSaturation * 1.15), Math.min(c.hslLightness, 0.40), 1) : c
    }
    property color red: tuned("red")
    property color orange: tuned("orange")
    property color yellow: tuned("yellow")
    property color green: tuned("green")
    property color teal: tuned("teal")
    property color cyan: tuned("cyan")
    property color blue: tuned("blue")
    property color magenta: tuned("magenta")
    // what a state means, for chips, meters and alerts
    readonly property color ok: values.ok ? col("ok") : green
    readonly property color warn: values.warn ? col("warn") : yellow
    readonly property color bad: values.bad ? col("bad") : red
    Behavior on surfaceLowest { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surface { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surfaceLow { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surfaceContainer { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surfaceHigh { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on surfaceHighest { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on outline { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on outlineVariant { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on muted { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on fg { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on fgDim { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on primary { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on secondary { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on tertiary { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on red { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on orange { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on yellow { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on green { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on teal { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on cyan { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on blue { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }
    Behavior on magenta { enabled: rp.glide; ColorAnimation { duration: Tokens.ms(700); easing.type: Tokens.move } }

    // The file is watched and read without a process (WatchedJson: inotify + XMLHttpRequest; plasmashell runs
    // with QML_XHR_ALLOW_FILE_READ=1). rice.py replaces it on every wallpaper change, so every widget follows
    // its screen at once. Without that variable (the logout screen, the splash) a read never answers, so
    // after a short wait `cat` reads it through RiceShell (the screen's file, else the global palette.json).
    // An unchanged file leaves `values` alone: a new object re-runs every binding on the raw palette (the desk
    // layout, the rim stops, a module's art), and every palette re-reads at each colour scheme switch.
    property string raw: ""                     // the file as last taken
    function take(t) {
        if (!t || t === raw) return;
        try {
            const j = JSON.parse(t);
            if (j && j.primary) { raw = t; values = j; }
        } catch (e) {}
    }
    WatchedJson {
        id: file
        path: rp.output && !rp.given ? String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "")
                          + "/.local/state/rice/palette-" + rp.output + ".json" : ""
        debounce: 120                           // one read per burst of writes
        onChanged: rp.take(file.raw)
    }
    function refresh() {
        if (!output || given) return;
        file.read();
        viaShell.restart();
    }
    function shellRead() {
        sh.connectSource('cat "$HOME/.local/state/rice/palette-' + output + '.json" 2>/dev/null'
                         + ' || cat "$HOME/.local/state/rice/palette.json" #pal ' + output);
    }
    // no answer, or no file for this screen: the shell's way (the global palette as the fallback)
    Timer { id: viaShell; interval: 250; onTriggered: if (!rp.given && (!file.answered || !file.value)) rp.shellRead() }
    RiceShell {
        id: sh
        onNewData: (source, data) => rp.take(data["stdout"] ?? "")
    }
    readonly property color themeAccent: Kirigami.Theme.highlightColor
    onThemeAccentChanged: refresh()
    onOutputChanged: viaShell.restart()         // (the watch reads the new screen's file by itself)
    Component.onCompleted: viaShell.restart()
}
