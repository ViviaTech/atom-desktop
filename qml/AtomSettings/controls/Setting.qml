// One of Atom's settings by its name (atom/options/table.py), for a page to show and change: `value` is what it will be with
// what's changed on the pages (the file's until they have been read), set() changes it there; Apply saves.
import QtQml
import Atom
import AtomSettingsBackend 1.0

QtObject {
    required property string path
    readonly property var declared: Prefs.option(path) || ({})         // {kind, default, lo, hi, step...}
    readonly property var value: AtomBackend.values[path] ?? Prefs.get(path)

    function set(next) { AtomBackend.set(path, next) }
}
