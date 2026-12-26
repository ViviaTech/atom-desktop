import QtQuick

// What a bar button shows live (com.viviatech.button, atom/buttons.py): the root of the file a button names (docs/ADDONS.md).
// It draws nothing: the widget does, the same for every button. Set what you know, leave the rest.
//
//   import Atom
//   BarButton {                                     // the room's lights (qml/Atom/buttons/Room.qml)
//       present: RoomLight.present
//       lit: RoomLight.anyOn
//       tip: "Lamp: warm, 40%"
//       onMiddleClicked: RoomLight.setAll(!RoomLight.anyOn)
//       onScrolled: notches => RoomLight.nudge(notches * 5)
//   }
Item {
    visible: false
    // given by the widget
    property var pal: null                  // the screen's RicePalette
    property string screenName: ""
    property bool dry: false                // a test session: say what you'd do, do nothing

    property bool present: true             // false: nothing to press now, the button leaves the bar
    property bool lit: true                 // false: drawn muted (off)
    property bool news: false               // a dot: something waits behind it
    property bool busy: false               // working on what was asked
    property string icon: ""                // "" = the button's own icon (Material Symbols)
    property string label: ""               // "" = its own label (the tooltip's title)
    property string tip: ""                 // under the title

    signal clicked()                        // a click, for a button with no `panel`, `run` or `toggle`
    signal middleClicked()
    signal scrolled(int notches)            // the wheel, away from you positive
}
