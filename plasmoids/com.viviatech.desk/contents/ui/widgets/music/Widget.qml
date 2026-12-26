import QtQuick
import Atom

// What's playing, only while something is: a card with its cover, its words and, under the pointer, the controls (MediaCard.qml).
// As a line of the clock's: the song and who it's by.
DeskWidget {
    id: music
    readonly property var player: desk ? desk.player : null
    readonly property bool playing: !!player && player.present
    shown: playing
    line: playing ? "♫  " + player.track + (player.artist ? " — " + player.artist : "") : ""
    shadow: false
    touch: [card]
    MediaCard {
        id: card
        visible: !music.brief
        anchors.fill: parent
        pal: music.pal
        m: music.player
        hovered: music.hovered
    }
}
