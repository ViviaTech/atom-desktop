import QtQuick
import QtQuick.Window
import Atom
import Rice

// A wallpaper that moves (atom/moving.py): the video over the still that KDE shows, inside the desktop's own window, under its icons. It comes in over
// the still and goes back to it. It rests while nobody can see it (a window over all of it, a page of Atom's, a screen that's off), on battery, and
// where animations are off; after a while of that it's let go of, and only the still is there.
Item {
    id: m
    property string screenName: ""
    property string video: ""           // "": the wallpaper is a picture
    readonly property bool covered: Windows.isFullscreen(screenName) || Windows.maximized[screenName] === true
    readonly property bool rests: dark || Shell.screensOff || Tokens.speed === 0 || Shell.holdsScreen(screenName) || Shell.posed === screenName
                                  || (covered && Prefs.get("wallpaper.rest_covered") === true) || (Battery.unplugged && Prefs.get("wallpaper.rest_battery") === true)
    readonly property bool plays: hold.item !== null && hold.item.moving

    property string now: ""             // the one that's loaded: the next waits until it has faded
    property bool kept: !rests
    onRestsChanged: if (!rests) kept = true
    Component.onCompleted: { kept = !rests; next() }
    onVideoChanged: next()
    onKeptChanged: next()
    function next() { if (hold.opacity === 0) now = kept ? video : "" }
    Timer { interval: 60000; running: m.rests && m.kept; onTriggered: m.kept = false }

    Loader {
        id: hold
        anchors.fill: parent
        active: m.now !== ""
        source: "MovingPicture.qml"
        opacity: m.kept && m.now === m.video && item !== null && item.ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.ms(900); easing.type: Easing.InOutSine } }
        onOpacityChanged: if (opacity === 0) Qt.callLater(m.next)
        onStatusChanged: if (status === Loader.Error) console.warn("atom desk: a wallpaper that moves needs Qt Multimedia")
        Binding { target: hold.item; property: "video"; value: m.now; when: hold.status === Loader.Ready }
        Binding { target: hold.item; property: "playing"; value: !m.rests; when: hold.status === Loader.Ready }
        Connections { target: hold.item; function onFailed(why) { console.warn("atom desk:", m.now, why) } }
    }

    // is the screen on? KWin asks nothing of windows on one that's off: every few seconds one frame is asked for, and looked whether it came
    property bool dark: false
    property bool came: true
    Timer {
        interval: 4000; repeat: true
        running: m.now !== "" && m.kept && !Shell.screensOff && (!m.rests || m.dark)
        onRunningChanged: m.came = true
        onTriggered: { m.dark = !m.came; m.came = false; if (m.Window.window) m.Window.window.update() }
    }
    Connections { target: Shell; function onScreensOffChanged() { m.dark = false } }        // (told outright: it goes on at once as they wake)
    Connections { target: m.Window.window; enabled: !m.came; function onFrameSwapped() { m.came = true; m.dark = false } }

    readonly property string says: now ? (plays ? "plays" : "rests") : "still"
    onSaysChanged: if (Shell.debug) console.warn("ATOM moving", screenName, says)
}
