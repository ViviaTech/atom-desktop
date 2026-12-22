import QtQuick
import QtQuick.Effects

// The on-screen keyboard's keys wearing a material of their own (Prefs.keys().material): one field as big as the
// keyboard, cut to the keys. `rects`: [{ x, y, width, height, radius }] in this item. What's on each key is drawn over it.
Item {
    id: kf
    property var rects: []
    property string material: ""
    property var pal: null
    property point screenPos: Qt.point(0, 0)
    property size screenSize: Qt.size(Math.max(1, width), Math.max(1, height))
    Item {
        id: cut
        anchors.fill: parent
        visible: false
        layer.enabled: true
        Repeater {
            model: kf.rects.length
            Rectangle {
                required property int index
                readonly property var r: kf.rects[index] || ({ x: 0, y: 0, width: 0, height: 0, radius: 0 })
                x: r.x; y: r.y; width: r.width; height: r.height; radius: r.radius
            }
        }
    }
    Material {
        anchors.fill: parent
        material: kf.material
        pal: kf.pal
        screenPos: kf.screenPos
        screenSize: kf.screenSize
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: cut; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
    }
}
