import QtQuick.Dialogs

// The system's own file window, for a picture from anywhere (the one window that isn't Atom's).
FileDialog {
    signal chosen(string path)
    title: "Pick a picture"
    nameFilters: ["Pictures (*.jpg *.jpeg *.png *.webp *.avif *.jxl)"]
    onAccepted: chosen(decodeURIComponent(String(selectedFile).replace(/^file:\/\//, "")))
}
