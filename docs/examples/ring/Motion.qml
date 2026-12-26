import QtQuick
import Rice

// How it goes from one item to the next: as Fade does (no travel), a little slower. For motion of your own, and for what
// `mark` is handed: qml/Rice/selectors/README.md.
SelectorFade {
    inMs: 160
    outMs: 220
    landFrom: 10                                // it closes in from this far off
    mark: Qt.resolvedUrl("Mark.qml")            // how it looks (leave this out for Atom's own ring)
}
