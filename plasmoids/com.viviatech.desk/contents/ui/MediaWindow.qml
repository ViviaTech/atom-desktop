import QtQuick
import Rice

// Now playing, beside the clock on one screen, only while something plays (MediaCard.qml is what's drawn). Its colours are
// the screen's palette (a glass card, like the bar's islands).
DeskWindow {
    id: mw
    box: d.lay ? d.lay.media : null
    shown: d.desk.media === true && !!d.player && d.player.present

    HoverHandler { id: hover }

    // flush with the quiet clock's text above it (that clock keeps that much padding inside its window), or at its own place
    // beside a face (`mediaAlign`: atom/deskclock.py)
    readonly property bool flushRight: d.lay ? (d.lay.mediaAlign || d.lay.align) === "right" : true
    readonly property real inset: d.lay && !d.lay.mediaAlign ? Math.round(Math.max(d.lay.clock.h * 0.07, 30)) : 0     // = ClockWindow.pad
    MediaCard {
        anchors.fill: parent
        anchors.leftMargin: mw.flushRight ? 0 : mw.inset
        anchors.rightMargin: mw.flushRight ? mw.inset : 0
        pal: mw.d.pal
        m: mw.d.player
        hovered: hover.hovered
    }
}
