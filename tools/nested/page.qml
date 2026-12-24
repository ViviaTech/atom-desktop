import QtQuick
import QtQuick.Window
// A page of text over the whole screen, for reading what lies over it: white (PAGE=dark: a dark one). It says what's typed.
Window {
    id: win
    readonly property bool dark: Qt.application.arguments.indexOf("dark") >= 0
    visible: true; visibility: Window.Maximized; flags: Qt.FramelessWindowHint; width: 1600; height: 850; title: "a page"
    color: dark ? "#16181d" : "#ffffff"
    onActiveChanged: console.warn("ATOM-TEST page active", active)
    TextInput { id: ti; x: 60; y: 20; width: 600; focus: true; color: win.dark ? "#eeeeee" : "#111111"; font.pixelSize: 28; font.bold: true
        onTextChanged: console.warn("ATOM-TEST page typed", JSON.stringify(text)) }
    Text {
        x: 60; y: 70; width: win.width - 120
        wrapMode: Text.Wrap
        color: win.dark ? "#d8dade" : "#1b1b1f"
        font.pixelSize: 17
        lineHeight: 1.35
        text: new Array(24).fill("The quick brown fox jumps over the lazy dog while the invoice for March waits on the desk, and the numbers 1,204.50 and 98.10 still need a second look before Friday.").join(" ")
    }
}
