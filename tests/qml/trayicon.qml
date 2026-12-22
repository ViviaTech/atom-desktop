import QtQml
import Atom.Native

// tests/qml/trayicon_host.py: the tray's icons, for Python to look at
Instantiator {
    model: Tray
    delegate: QtObject {
        required property string appId
        required property string iconSource
    }
}
