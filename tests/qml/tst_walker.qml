import QtQuick
import QtTest
import Rice
import "../../qml/Atom/panels/parts" as Parts

// The walker lies over its panel (qml/Atom/panels/parts/Walker.qml): what's under it still knows the pointer is on it, and the pointer
// moving puts the keys' ring away (tests/test_control_levels.py runs it with qmltestrunner).
Item {
    id: root
    width: 300; height: 200
    RicePalette { id: pal }
    Item {
        anchors.fill: parent
        Item {
            id: page
            anchors.fill: parent
            MouseArea {
                id: button
                property bool focusStop: true
                property string stopLabel: "A button"
                x: 20; y: 20; width: 200; height: 100
                hoverEnabled: true
            }
        }
        Parts.Walker { id: walk; anchors.fill: parent; page: page; pal: pal }
    }
    TestCase {
        name: "Walker"
        when: windowShown
        function test_the_pointer_reaches_what_is_under_it() {
            mouseMove(root, 40, 40)
            mouseMove(root, 60, 60)
            tryVerify(() => button.containsMouse)
            walk.press(Qt.Key_Down)
            verify(walk.keyed)
            mouseMove(root, 90, 80)
            tryVerify(() => !walk.keyed)
            verify(button.containsMouse)
        }
    }
}
