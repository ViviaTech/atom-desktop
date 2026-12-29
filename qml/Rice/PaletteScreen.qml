import QtQuick
import QtCore
import org.kde.kirigami as Kirigami

// One screen's colours and their fade to a new wallpaper's (PaletteHub makes one for each screen somebody reads). The file is watched
// and read without a process (WatchedJson: inotify + XMLHttpRequest; plasmashell runs with QML_XHR_ALLOW_FILE_READ=1). rice.py replaces
// it on every wallpaper change, so everything on the screen follows at once. Without that variable (the splash) a read never answers, so
// after a short wait `cat` reads it through RiceShell (the screen's file, else the global palette.json).
// An unchanged file leaves the values alone: a new object re-runs every binding on the raw palette (the desk's layout, the rim's stops,
// an add-on's art).
Item {
    id: ps
    visible: false
    required property string output      // "": no screen, the global palette
    property int users: 0               // the RicePalettes reading it
    readonly property alias pal: colours
    readonly property bool loaded: colours.loaded
    // The colours for what isn't in sight: they stand still through a fade and are the new ones once it's over (one step instead of one
    // a frame). What comes into sight meanwhile reads `pal`, so it's where everything else is.
    property var still: null
    readonly property bool fading: settled.running

    RicePalette {
        id: colours
        given: true
        onValuesChanged: {
            if (colours.glide && Tokens.ms(700) > 0) settled.restart()
            else { settled.stop(); ps.still = colours.aims() }
        }
    }
    Timer { id: settled; interval: Tokens.ms(700) + 60; onTriggered: ps.still = colours.aims() }

    property string raw: ""             // the file as last taken
    function take(t) {
        if (!t || t === ps.raw) return
        try {
            const j = JSON.parse(t)
            if (j && j.primary) { ps.raw = t; colours.values = j }
        } catch (e) {}
    }
    readonly property string folder: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.local/state/rice/"
    WatchedJson {
        id: file
        path: ps.output ? ps.folder + "palette-" + ps.output + ".json" : ""
        debounce: 120                   // one read per burst of writes
        onChanged: ps.take(file.raw)
    }
    // no answer, or no file for this screen: the shell's way (the global palette as the fallback)
    Timer { id: viaShell; interval: 250; running: true; onTriggered: if (ps.users > 0 && (!file.answered || !file.value)) ps.shellRead() }
    function shellRead() {
        sh.connectSource('cat "$HOME/.local/state/rice/palette-' + ps.output + '.json" 2>/dev/null'
                         + ' || cat "$HOME/.local/state/rice/palette.json" #pal ' + ps.output)
    }
    RiceShell { id: sh; onNewData: (source, data) => ps.take(data["stdout"] ?? "") }

    // KDE's colours changed: a wallpaper did, look again. It's the app's own accent, here outside of every bar: a bar hands its widgets
    // this very palette's primary as theirs (AtomBar AppletSlot), and that one glides, a new value a frame. Never read the file for it.
    readonly property color themeAccent: Kirigami.Theme.highlightColor
    onThemeAccentChanged: { file.poke(); viaShell.restart() }
}
