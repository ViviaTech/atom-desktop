import QtQuick.Dialogs

// The system's own file window (the one window that isn't Atom's): a file of `kinds` from anywhere, or where to `save` one.
FileDialog {
    property var kinds: ["All files (*)"]
    property bool saves: false
    signal chosen(string path)
    fileMode: saves ? FileDialog.SaveFile : FileDialog.OpenFile
    nameFilters: kinds
    onAccepted: chosen(decodeURIComponent(String(selectedFile).replace(/^file:\/\//, "")))
}
