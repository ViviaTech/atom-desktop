import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kitemmodels as KItemModels
import Atom
import Rice

// The clipboard's history (Meta+V; Klipper, kept alive by Atom Notify): a search field and what you copied lately, the lines
// you pinned above it (KDE's starred ones). The arrows walk it from the search field, starting on the latest copy; Enter (or
// a click) makes a line the clipboard again, Delete forgets it, Ctrl+P pins it. Pictures show, files go by their name.
// What's forgotten, one line or the whole history (never the pinned ones), only hides for a few seconds, with an Undo; it's
// gone for good after that, or as soon as the panel closes. Esc closes.
FocusScope {
    id: cb
    property RicePalette ricePalette: null
    property string screenName: ""
    property real ui: 1
    property real maxHeight: 0
    property string kind: ""
    property var args: ({})
    readonly property RicePalette pal: ricePalette
    function u(n) { return Math.round(n * ui) }
    readonly property var history: Notify.clipboard
    readonly property int pinned: history.starredCount
    readonly property string query: search.text.trim().toLowerCase()

    implicitWidth: u(420)
    implicitHeight: col.implicitHeight
    function enter() { search.text = ""; search.forceActiveFocus(); resort(); toLatest() }
    function take(uuid) { settle(); history.moveToTop(uuid); Shell.close() }

    // ------------------------------------------------------------------ forgotten, but not yet
    property var hiding: []                 // the uuids
    property string said: ""
    Timer { id: grace; interval: 6000; onTriggered: cb.settle() }
    function forget(uuids, words) {
        settle()
        const next = list.currentIndex
        hiding = uuids
        said = words
        if (list.count) go(Math.min(next, list.count - 1))      // (on the line that came up in its place)
        grace.restart()
    }
    function undo() { grace.stop(); hiding = []; said = "" }
    function settle() {
        const gone = hiding
        undo()
        // the oldest first: the latest is the clipboard itself, and Klipper puts the next line there when it goes
        for (let i = gone.length - 1; i >= 0; i--) history.remove(gone[i])
    }
    function clearAll() {
        const out = []
        for (let r = 0; r < history.count; r++) {
            const at = history.index(r, 0)
            if (!history.data(at, roles.starred)) out.push(String(history.data(at, roles.uuid)))
        }
        if (out.length) forget(out, "History cleared")
    }
    Connections { target: Shell; function onKindChanged() { if (Shell.kind !== cb.kind) cb.settle() } }
    Component.onDestruction: settle()

    readonly property var roles: ({ uuid: history.KItemModels.KRoleNames.role("uuid"), starred: history.KItemModels.KRoleNames.role("starred") })
    KItemModels.KSortFilterProxyModel {     // the pinned lines first, then the others as they were copied
        id: shown
        sourceModel: cb.history
        sortColumn: 0
        sortRoleName: "starred"
        sortOrder: Qt.DescendingOrder
        filterRowCallback: {
            const q = cb.query, hide = cb.hiding, model = cb.history, roles = cb.roles
            return (row, parent) => {
                const at = model.index(row, 0, parent)
                return (!q || String(model.data(at, Qt.DisplayRole) ?? "").toLowerCase().indexOf(q) >= 0)
                    && (!hide.length || hide.indexOf(String(model.data(at, roles.uuid))) < 0)
            }
        }
    }

    // A line that's new, moved or pinned goes behind its equals in a sorted proxy: back to the history's own order first, then
    // the pinned ones up (in this sequence: unsorted and descending is the order turned round, and changing the order sorts by
    // column 0 again). The highlight stays on its line.
    function resort() {
        shown.sortOrder = Qt.AscendingOrder
        shown.sortColumn = -1
        shown.sortColumn = 0
        shown.sortOrder = Qt.DescendingOrder
        for (let r = 0; litLine && r < shown.rowCount(); r++)
            if (String(shown.data(shown.index(r, 0), roles.uuid)) === litLine) { go(r); return }
    }
    property string litLine: ""              // the line the highlight is on
    function go(i) {
        list.currentIndex = i
        litLine = i >= 0 && i < shown.rowCount() ? String(shown.data(shown.index(i, 0), roles.uuid)) : ""
        list.positionViewAtIndex(i, ListView.Contain)
        if (list.currentItem) Reader.stop(list.currentItem)
    }
    Connections {
        target: cb.history
        function onRowsInserted() { Qt.callLater(cb.resort) }
        function onRowsMoved() { Qt.callLater(cb.resort) }
        function onModelReset() { Qt.callLater(cb.resort) }
        function onDataChanged() { Qt.callLater(cb.resort) }
    }

    // ------------------------------------------------------------------ the keys, from the search field
    property bool keyed: true               // the keys were used last (Meta+V is one): their hints show
    function toLatest() { go(query ? 0 : Math.min(pinned, Math.max(0, list.count - 1))) }
    onQueryChanged: Qt.callLater(() => { if (cb) cb.toLatest() })
    function step(n) {
        if (!list.count) return
        keyed = true
        go(Math.max(0, Math.min(list.count - 1, list.currentIndex + n)))
        if (Shell.debug) console.warn("ATOM clipboard at", list.currentIndex, JSON.stringify(list.currentItem ? list.currentItem.text : ""))
    }
    function key(event) {
        const k = event.key, line = list.currentItem
        if (k === Qt.Key_Up || k === Qt.Key_Down) step(k === Qt.Key_Up ? -1 : 1)
        else if (k === Qt.Key_PageUp || k === Qt.Key_PageDown) step(k === Qt.Key_PageUp ? -5 : 5)
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (line) take(line.uuid) }
        else if (k === Qt.Key_Delete && line && search.cursorPosition === search.length && !search.selectedText) line.drop()
        else if (k === Qt.Key_P && event.modifiers === Qt.ControlModifier) { if (line) line.pin() }
        else if (k === Qt.Key_Z && event.modifiers === Qt.ControlModifier && hiding.length) undo()
        else return
        keyed = true
        event.accepted = true
    }

    component Said: Text {
        color: cb.pal.fgDim
        font.family: Tokens.font.ui
        font.pixelSize: cb.u(12)
    }
    component Act: Text {                   // a small button of words
        id: act
        signal clicked()
        Accessible.role: Accessible.Button
        Accessible.name: act.text
        Accessible.onPressAction: act.clicked()
        color: actMa.containsMouse ? cb.pal.fg : cb.pal.primary
        font.family: Tokens.font.ui
        font.weight: Font.DemiBold
        font.pixelSize: cb.u(12)
        MouseArea { id: actMa; anchors.fill: parent; anchors.margins: -cb.u(7); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: act.clicked() }
    }

    component Tool: Text {                  // a glyph on a line, there with the highlight
        id: tool
        property bool on: true
        property string name: ""
        signal clicked()
        Accessible.role: Accessible.Button
        Accessible.name: tool.name
        Accessible.onPressAction: tool.clicked()
        width: cb.u(26); height: cb.u(26)
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        opacity: on ? 1 : 0
        color: toolMa.containsMouse ? cb.pal.fg : cb.pal.fgDim
        font.family: Tokens.font.icons
        font.pixelSize: cb.u(16)
        MouseArea { id: toolMa; anchors.fill: parent; enabled: tool.on; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tool.clicked() }
    }

    ColumnLayout {
        id: col
        width: cb.width
        spacing: cb.u(10)
        Rectangle {
            id: field
            Layout.fillWidth: true
            implicitHeight: cb.u(44)
            radius: height / 2
            color: C.alpha(cb.pal.fg, 0.06)
            border.width: 1
            border.color: search.activeFocus ? C.alpha(cb.pal.primary, 0.7) : C.alpha(cb.pal.edge, Tokens.alpha.outline)
            Text {
                id: lens
                x: cb.u(16)
                anchors.verticalCenter: parent.verticalCenter
                text: "content_paste_search"
                color: cb.pal.primary
                font.family: Tokens.font.icons
                font.pixelSize: cb.u(20)
            }
            TextInput {
                id: search
                anchors { left: lens.right; leftMargin: cb.u(10); right: parent.right; rightMargin: cb.u(16); top: parent.top; bottom: parent.bottom }
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: cb.pal.fg
                font.family: Tokens.font.ui
                font.pixelSize: cb.u(14)
                focus: true
                Accessible.name: "Search what you copied"
                Keys.onPressed: event => cb.key(event)
                Text {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: !search.text
                    text: "Search what you copied"
                    color: cb.pal.fgDim
                    font: search.font
                }
            }
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.preferredHeight: count ? Math.min(contentHeight, cb.u(440), cb.maxHeight > 0 ? Math.max(cb.u(120), cb.maxHeight - field.height - foot.height - 2 * col.spacing) : cb.u(440))
                                          : cb.u(72)
            clip: true
            spacing: cb.u(4)
            model: shown
            boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: false
            section.property: "starred"
            section.delegate: Item {        // "Pinned" and "Lately", once something's pinned
                id: head
                required property string section
                width: ListView.view.width
                readonly property bool on: cb.pinned > 0 && !cb.query
                height: on ? cb.u(26) : 0
                Said { visible: head.on; x: cb.u(12); anchors.verticalCenter: parent.verticalCenter; text: head.section === "true" ? "Pinned" : "Lately"; font.weight: Font.DemiBold }
            }
            delegate: Rectangle {
                id: entry
                required property var model
                required property int index
                readonly property string uuid: String(model.uuid || "")
                readonly property int kind: Number(model.type) || 2         // Klipper's: 2 text, 4 a picture, 8 files
                readonly property string text: String(model.display || "").trim()
                readonly property bool picture: kind === 4
                // (one address in a line of its own; several files come as one line, spaces between them)
                readonly property var files: kind === 8 || /^file:\/\/\S+(\s+file:\/\/\S+)*$/.test(text) ? text.split(/\s+/).filter(f => f) : []
                readonly property string image: picture ? String(model.decoration || "")
                                              : files.length === 1 && /\.(png|jpe?g|webp|gif|bmp|svg|avif)$/i.test(files[0]) ? files[0] : ""
                readonly property bool star: !!model.starred
                readonly property bool lit: ListView.isCurrentItem
                readonly property bool latest: index === (cb.query ? -1 : cb.pinned)
                Accessible.role: Accessible.ListItem
                Accessible.name: (picture ? "A picture" : files.length ? files.map(name).join(", ") : text.slice(0, 200)) + (star ? ", pinned" : "")
                Accessible.onPressAction: cb.take(uuid)
                function pin() { model.starred = !model.starred }
                function drop() { cb.forget([uuid], "Removed") }
                function name(url) { let s = url.replace(/\/+$/, "").split("/").pop(); try { s = decodeURIComponent(s) } catch (e) { void e } return s }
                width: ListView.view.width
                height: Math.max(cb.u(44), body.height + cb.u(16))
                radius: cb.u(12)
                color: lit ? C.alpha(cb.pal.primary, 0.16) : "transparent"
                Behavior on color { ColorAnimation { duration: Tokens.fast } }
                Rectangle {                 // the line the keys or the pointer are on
                    anchors.fill: parent; radius: parent.radius; color: "transparent"
                    border.width: Math.max(1, cb.u(1.5)); border.color: cb.pal.primary
                    opacity: entry.lit && cb.keyed ? 0.9 : 0
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: cb.pointed(entry.index, mapToItem(null, mouseX, mouseY))
                    onPositionChanged: mouse => cb.pointed(entry.index, mapToItem(null, mouse.x, mouse.y))
                    onClicked: cb.take(entry.uuid)
                }
                Text {
                    id: kindGlyph
                    x: cb.u(12)
                    anchors.verticalCenter: parent.verticalCenter
                    text: entry.picture || entry.image ? "image" : entry.files.length ? "draft" : /^https?:\/\/\S+$/.test(entry.text) ? "link" : entry.latest ? "content_paste" : "notes"
                    color: entry.latest ? cb.pal.primary : cb.pal.fgDim
                    font.family: Tokens.font.icons
                    font.pixelSize: cb.u(18)
                }
                Row {
                    id: body
                    anchors { left: kindGlyph.right; leftMargin: cb.u(10); right: tools.left; rightMargin: cb.u(8); verticalCenter: parent.verticalCenter }
                    spacing: cb.u(10)
                    Kirigami.ShadowedImage {
                        id: thumb
                        visible: status === Image.Ready
                        readonly property size own: entry.model.imageSize ?? Qt.size(0, 0)
                        readonly property real k: entry.picture && own.height > 0 ? own.width / own.height : 1
                        height: cb.u(entry.picture ? 64 : 40)
                        width: Math.min(height * k, body.width * 0.6)
                        source: entry.image
                        sourceSize.height: cb.u(128)
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        radius: cb.u(7)
                        color: "transparent"
                        border.width: 1
                        border.color: C.alpha(cb.pal.edge, Tokens.alpha.outline)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: body.width - (thumb.visible ? thumb.width + body.spacing : 0)
                        text: entry.picture ? "Picture" + (entry.model.imageSize && entry.model.imageSize.width > 0 ? "\n" + entry.model.imageSize.width + " × " + entry.model.imageSize.height : "")
                            : entry.files.length > 1 ? entry.name(entry.files[0]) + " and " + (entry.files.length - 1) + " more"
                            : entry.files.length ? entry.name(entry.files[0]) : entry.text.replace(/\n\s*\n+/g, "\n")
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        color: cb.pal.fg
                        font.family: Tokens.font.ui
                        font.pixelSize: cb.u(13)
                    }
                }
                Row {                       // pin it, forget it
                    id: tools
                    anchors { right: parent.right; rightMargin: cb.u(8); verticalCenter: parent.verticalCenter }
                    Tool { text: "push_pin"; name: entry.star ? "Unpin" : "Pin"; on: entry.lit || entry.star; font.variableAxes: ({ "FILL": entry.star ? 1 : 0 }); onClicked: entry.pin() }
                    Tool { text: "close"; name: "Remove"; on: entry.lit; onClicked: entry.drop() }
                }
            }
            Said {
                anchors.centerIn: parent
                width: parent.width - cb.u(48)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                visible: list.count === 0
                text: cb.query ? "Nothing you copied has “" + search.text.trim() + "” in it" : "Nothing copied yet"
                font.pixelSize: cb.u(13)
            }
        }
        Item {                              // the keys; what was just forgotten; the whole history
            id: foot
            Layout.fillWidth: true
            implicitHeight: cb.u(20)
            Said {
                anchors { left: parent.left; leftMargin: cb.u(12); right: ends.left; rightMargin: cb.u(12); verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: cb.said ? cb.said : cb.keyed && list.count ? "↑↓ choose   Enter copy   Del remove   Ctrl+P pin" : ""
                font.pixelSize: cb.u(cb.said ? 12 : 11)
            }
            Row {
                id: ends
                anchors { right: parent.right; rightMargin: cb.u(12); verticalCenter: parent.verticalCenter }
                Act { visible: cb.hiding.length > 0; text: "Undo"; onClicked: { cb.undo(); search.forceActiveFocus() } }
                Act { visible: !cb.hiding.length && !cb.query && list.count > cb.pinned; text: "Clear history"; onClicked: cb.clearAll() }
            }
        }
    }

    // the pointer takes the highlight once it moves (a list that scrolls under a resting pointer doesn't)
    property var pointerAt: null
    function pointed(i, p) {
        const moved = pointerAt && Math.abs(p.x - pointerAt.x) + Math.abs(p.y - pointerAt.y) > 1
        pointerAt = p
        if (moved && i !== list.currentIndex) { keyed = false; list.currentIndex = i; litLine = list.itemAtIndex(i)?.uuid ?? "" }
    }
    // (the nested tests: what it shows, and where the words in its corner are)
    onSaidChanged: if (Shell.debug) console.warn("ATOM clipboard says", JSON.stringify(said))
    function tell() {
        const out = []
        for (let i = 0; i < list.count; i++) { const it = list.itemAtIndex(i); if (it) out.push((it.star ? "*" : "") + (it.picture ? "picture" : it.text)) }
        const g = ends.mapToItem(null, ends.width / 2, ends.height / 2)
        console.warn("ATOM clipboard shows", JSON.stringify(out), "at", list.currentIndex, "pinned", pinned, "height", Math.round(list.contentHeight), "corner", Math.round(g.x), Math.round(g.y))
    }
    Timer { running: Shell.debug && cb.visible; interval: 400; repeat: true; property string was: ""; onTriggered: { const now = list.count + "|" + list.currentIndex + "|" + cb.pinned + "|" + cb.hiding.length + "|" + cb.query; if (now !== was) { was = now; cb.tell() } } }
}
