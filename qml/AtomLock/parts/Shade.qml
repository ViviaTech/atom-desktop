import QtQuick

// A soft dark round the edges of the picture, so light ink reads over it (`depth`: how dark, 0 none).
ShaderEffect {
    property real depth: 0.3
    property point centre: Qt.point(0.5, 0.36)
    visible: depth > 0 && opacity > 0
    fragmentShader: Qt.resolvedUrl("shade.frag.qsb")
}
