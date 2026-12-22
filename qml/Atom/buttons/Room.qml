import QtQuick
import Atom

// The room's lights on a button of their own (Atom RoomLight): lit while any is on; the middle button turns them all
// on or off, the wheel dims them. There while your lights' drivers answer.
BarButton {
    id: b
    present: RoomLight.present
    lit: RoomLight.anyOn
    label: RoomLight.roomTitle
    tip: RoomLight.summary + "\nMiddle-click: all on or off  ·  wheel: dim"
    onMiddleClicked: if (!b.dry) RoomLight.setAll(!RoomLight.anyOn)
    onScrolled: notches => { if (!b.dry) RoomLight.nudge(notches * 5) }
}
