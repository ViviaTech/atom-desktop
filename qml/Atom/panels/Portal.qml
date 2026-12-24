import QtQuick
import Atom
import Rice

// A bar widget's own popup on the shell's sheet: the widget registered its content (Shell.portal) and it
// is made here, in the widget's context, so it keeps reading the widget's data (system stats, a module's
// usage). Sized by the content's implicit size (one taller than the screen's room scrolls here, or in itself if it declares
// `maxHeight`, as any panel: Sheet.qml; `at`: the item the keys are on, kept in sight; one with a `pal` gets the sheet's palette) and drawn larger where the screen's size or the system's text asks
// for it (`size`; one with a `ui` sees to that itself); gone with the panel. A content that takes keys says `focus: true` on its root, and gets them.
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
    readonly property real size: hosted && hosted.ui === undefined ? Math.max(1, ui) : 1      // (its small print stays readable)
    implicitWidth: hosted ? Math.ceil(hosted.implicitWidth * size) : 0
    readonly property bool scrolls: !!hosted && hosted.maxHeight === undefined
    readonly property real whole: hosted ? Math.ceil(hosted.implicitHeight * size) : 0
    implicitHeight: scrolls && maxHeight > 0 ? Math.min(whole, maxHeight) : whole
    Flickable {
        id: view
        anchors.fill: parent
        contentHeight: Math.max(height, portal.scrolls ? portal.whole : 0)
        interactive: contentHeight > height + 1
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds
        Item {
            id: holder
            width: portal.width / portal.size
            height: view.contentHeight / portal.size
            scale: portal.size
            transformOrigin: Item.TopLeft
        }
    }
    readonly property Item at: hosted && hosted.at !== undefined ? hosted.at : null
    onAtChanged: {
        if (!at || !view.interactive) return
        const y = at.mapToItem(view.contentItem, 0, 0).y, h = at.height * size, room = 24 * size
        slide.to = Math.max(0, Math.min(view.contentHeight - view.height, y - room < view.contentY ? y - room
                            : y + h + room > view.contentY + view.height ? y + h + room - view.height : view.contentY))
        slide.restart()
    }
    NumberAnimation { id: slide; target: view; property: "contentY"; duration: Tokens.base; easing.type: Tokens.move }
    Component.onCompleted: {
        if (!content) return
        hosted = content.createObject(holder, { width: Qt.binding(() => holder.width) })
        if (hosted && hosted.maxHeight !== undefined) hosted.maxHeight = Qt.binding(() => portal.maxHeight / portal.size)
        // (its own palette is the bar's; the sheet's knows what glass the words lie on)
        if (hosted && hosted.pal !== undefined) hosted.pal = Qt.binding(() => portal.ricePalette)
    }
    Component.onDestruction: if (hosted) hosted.destroy()
    function enter() { forceActiveFocus() }
}
