import QtQuick

// The screen's wallpaper, frosted, lined up with it under a window whose top left is at `origin` there.
Image {
    required property var desk
    property point origin: Qt.point(0, 0)
    readonly property string frost: (desk.pal && desk.pal.values && desk.pal.values._glassFull) || ""
    x: -origin.x; y: -origin.y
    width: desk.screen.w; height: desk.screen.h
    source: frost ? "file://" + frost : ""
    fillMode: Image.Stretch
    smooth: true
}
