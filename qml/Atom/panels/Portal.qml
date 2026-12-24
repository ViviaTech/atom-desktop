import QtQuick
import Atom
import Rice

// A bar widget's own popup on the shell's sheet: the widget registered its content (Shell.portal) and it
// is made here, in the widget's context, so it keeps reading the widget's data (system stats, a module's
// usage). Sized by the content's implicit size (one that can be too tall declares `maxHeight` and scrolls in it, as any panel:
// Sheet.qml; one with a `pal` gets the sheet's palette); gone with the panel. A content that takes keys says `focus: true` on its root, and gets them.
FocusScope {
    id: portal
    property RicePalette ricePalette: null
    property string screenName: ""
    property real ui: 1
    property string kind: ""
    property var args: ({})
    readonly property Component content: Shell.portals[screenName + "/" + kind] || (kind === "apps" ? news : null)
    // (the notifications, opened by their key where no status island is on the bar)
    Component { id: news; NewsPanel { focus: true; pal: portal.ricePalette; ui: portal.ui; active: true } }
    property Item hosted: null
    property real maxHeight: 0
    implicitWidth: hosted ? hosted.implicitWidth : 0
    implicitHeight: hosted ? hosted.implicitHeight : 0
    Item { id: holder; anchors.fill: parent }
    Component.onCompleted: {
        if (!content) return
        hosted = content.createObject(holder, { width: Qt.binding(() => holder.width) })
        if (hosted && hosted.maxHeight !== undefined) hosted.maxHeight = Qt.binding(() => portal.maxHeight)
        // (its own palette is the bar's; the sheet's knows what glass the words lie on)
        if (hosted && hosted.pal !== undefined) hosted.pal = Qt.binding(() => portal.ricePalette)
    }
    Component.onDestruction: if (hosted) hosted.destroy()
    function enter() { forceActiveFocus() }
}
