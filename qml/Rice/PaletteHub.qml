pragma Singleton
import QtQuick

// The screens' colours, once per screen however many RicePalettes read them (60 with four screens): what a new wallpaper costs is one
// file read and one fade of 22 colours a screen, and everything on it is at the same point of that fade. RicePalette joins the screen it
// is for and leaves it as it goes; a screen that nobody reads any more is dropped a moment later (widgets being remade come back to it).
Item {
    id: hub
    visible: false

    property var made: ({})             // output -> its PaletteScreen (plain: nothing binds to it)

    // (loaded by its file's name: it draws on RicePalette, which draws on this)
    property Component kind: null
    function join(output) {
        let s = hub.made[output]
        if (!s) {
            if (!hub.kind) hub.kind = Qt.createComponent(Qt.resolvedUrl("PaletteScreen.qml"), hub)
            s = hub.kind.createObject(hub, { output: output })
            if (!s) { console.warn("atom palette:", hub.kind.errorString()); return null }
            hub.made[output] = s
        }
        s.users++
        return s
    }
    function leave(s) {
        if (s && --s.users <= 0) sweep.restart()
    }
    Timer {
        id: sweep
        interval: 3000
        onTriggered: {
            for (const o of Object.keys(hub.made)) {
                const s = hub.made[o]
                if (s.users > 0) continue
                delete hub.made[o]
                s.destroy()
            }
        }
    }
}
