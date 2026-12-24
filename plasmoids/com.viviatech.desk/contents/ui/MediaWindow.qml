import QtQuick
import Rice

// Now playing, under the clock on one screen, only while something plays (MediaCard.qml is what's drawn). Its colours are
// the screen's palette (a glass card, like the bar's islands).
DeskWindow {
    id: mw
    box: d.lay ? d.lay.media : null
    shown: d.desk.media === true && !!d.player && d.player.present

    HoverHandler { id: hover }

    // flush with the clock's text above it (the clock keeps that much padding inside its window)
    readonly property bool flushRight: d.lay ? d.lay.align === "right" : true
    readonly property real inset: d.lay ? Math.round(Math.max(d.lay.clock.h * 0.07, 30)) : 0     // = ClockWindow.pad
    MediaCard {
        anchors.fill: parent
        anchors.leftMargin: mw.flushRight ? 0 : mw.inset
        anchors.rightMargin: mw.flushRight ? mw.inset : 0
        pal: mw.d.pal
        m: mw.d.player
        hovered: hover.hovered
    }
}
