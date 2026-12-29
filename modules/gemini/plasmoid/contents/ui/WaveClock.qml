import QtQuick
import Rice

// The one clock behind everything that moves here (the star, the waves behind it, the light along the meter): 25 steps a second,
// whatever the screen's rate. An animation in the taskbar has the whole bar drawn at that rate for as long as an agent works.
// It runs while Gemini works and somebody can see it, a moment longer for the waves to die down, and not at all where animations are off.
Item {
    id: clock
    visible: false
    property bool working: false
    property bool ripples: true         // waves were asked for
    property bool seen: true            // the bar shows or the panel is open, and the screens are on

    readonly property bool moves: Tokens.speed > 0
    property real t: 0                  // seconds since it began to work
    property real energy: 0             // 0..1: how strong the waves are, and how far the star sways

    Timer {
        interval: 40
        repeat: true
        running: clock.seen && clock.moves && (clock.working || clock.energy > 0)
        onTriggered: {
            const to = clock.working && clock.ripples ? 1 : 0
            clock.energy += (to - clock.energy) * 0.1435
            clock.t += 0.04
            if (!to && clock.energy <= 0.008) { clock.energy = 0; if (!clock.working) clock.t = 0 }
        }
    }
    // (what ends out of sight isn't there any more when it's seen again)
    readonly property bool over: !clock.moves || !clock.seen && !clock.working
    onOverChanged: if (clock.over) { clock.energy = 0; clock.t = 0 }
}
