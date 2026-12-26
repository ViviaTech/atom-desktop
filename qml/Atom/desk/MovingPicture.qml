import QtQuick
import QtMultimedia

// A video filling its item as a wallpaper does, silent and over and over (Moving.qml loads it: QtMultimedia may not be installed).
Item {
    id: pic
    property url video: ""
    property bool playing: false
    property bool ready: false          // it has a picture to show
    readonly property bool moving: player.playing && player.position !== pic.start
    property int start: 0
    signal failed(string why)

    MediaPlayer {
        id: player
        source: pic.video
        videoOutput: out
        loops: MediaPlayer.Infinite
        onSourceChanged: pic.go()           // (told to play before it had one, it wouldn't)
        onErrorOccurred: (error, why) => pic.failed(why)
    }
    VideoOutput { id: out; anchors.fill: parent; fillMode: VideoOutput.PreserveAspectCrop }
    Connections {
        target: out.videoSink
        enabled: !pic.ready
        function onVideoFrameChanged() { pic.ready = true }
    }
    onPlayingChanged: go()
    Component.onCompleted: go()
    function go() {
        if (String(player.source) === "") return
        start = player.position
        if (playing) player.play(); else player.pause()
    }
}
