import QtQuick

// Soft quadrupole gravitational wave spacetime distortion behind the Gemini star.
// Diffused luminous warped crests (m=2 gravitational wave strain), zero hard sonar rings, over a calm aura (gravity_wave.frag).
// Drawn anew only as the clock steps (WaveClock.qml: `phase`, `energy`), so never at the screen's own rate; at rest nothing is.
ShaderEffect {
    id: gw
    property real energy: 0             // 0: only the aura
    property real phase: 1.4
    property bool hot: false
    property string starStyle: "iridescent"

    readonly property bool google: starStyle === "google4"
    readonly property size boxSize: Qt.size(width, height)
    readonly property color auraA: hot ? Qt.rgba(247 / 255, 118 / 255, 142 / 255, 0.28) : google ? Qt.rgba(66 / 255, 133 / 255, 244 / 255, 0.25) : Qt.rgba(155 / 255, 114 / 255, 203 / 255, 0.26)
    readonly property color auraB: hot ? Qt.rgba(224 / 255, 175 / 255, 104 / 255, 0.09) : google ? Qt.rgba(52 / 255, 168 / 255, 83 / 255, 0.09) : Qt.rgba(66 / 255, 133 / 255, 244 / 255, 0.10)
    readonly property real auraMid: hot ? 0.55 : 0.5
    readonly property var crests: hot ? ["#f7768e", "#ff9e64", "#f7768e", "#ff9e64"]
                                : google ? ["#4285f4", "#34a853", "#fbbc04", "#ea4335"]
                                : ["#4ecdc4", "#4285f4", "#9b72cb", "#d96570"]
    readonly property color col0: crests[0]
    readonly property color col1: crests[1]
    readonly property color col2: crests[2]
    readonly property color col3: crests[3]
    fragmentShader: Qt.resolvedUrl("gravity_wave.frag.qsb")
}
