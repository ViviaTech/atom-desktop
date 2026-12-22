import QtQuick

// The wallpaper's foreground as a mask for the whole screen (atom/lock.py), for the shaders that cut a face with it.
Image {
    property bool small: false
    readonly property bool ready: status === Image.Ready
    visible: false
    asynchronous: false
    cache: false
    smooth: true
    sourceSize.width: small ? 640 : 0
}
