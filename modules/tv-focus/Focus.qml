import QtQuick
import Rice

// TV focus as it is now (bin/tv-focus.py): what its switch and its button on the taskbar both say. `on`: only the TV is lit, by it or
// because it's the only screen left (a power blip once lost the layout it had saved, and with nothing to press there was no way back
// to the desk's screens: off lights them where KWin last had them). `ready`: a TV is there and switching would change something.
Item {
    id: f
    readonly property bool on: !!(kept.value && kept.value.on) || !!(seen.value && seen.value.alone)
    readonly property bool ready: !!(seen.value && seen.value.ready)
    readonly property string name: seen.value && seen.value.tv && seen.value.tv.name ? seen.value.tv.name : "the TV"
    readonly property string home: sh.home
    readonly property var program: ["python3", home + "/.config/plasma-rice/bin/tv-focus.py"]
    WatchedJson { id: kept; path: f.home + "/.local/state/rice/tv-focus.json" }
    WatchedJson { id: seen; path: f.home + "/.local/state/rice/tv-present.json" }        // (displayd looks after every change of screens)
    RiceShell { id: sh }
}
