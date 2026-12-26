import Atom.KdeWidgets

// A widget's settings in the engine Plasma makes for them, read by Reader.qml. By itself in a file: where Atom.KdeWidgets isn't there (it
// needs libplasma), only this doesn't load.
WidgetSettings { page: Qt.resolvedUrl("Reader.qml") }
