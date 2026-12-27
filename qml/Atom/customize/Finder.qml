pragma ComponentBehavior: Bound
import QtQuick
import Atom
import Rice
import "../panels/parts"
import "finder.js" as Find

// Find anything on the page, by any word somebody would use for it (finder.js). It opens from its button or from just typing; Up and Down
// pick, Enter goes there, Esc leaves it.
Item {
    id: finder
    required property Ui ui
    required property Here c
    required property var host
    property bool open: false
    property var all: []                        // everything there is, read as it opens
    property var pages: []                      // the system's settings (`rice.py pages`)
    property int at: 0
    readonly property var hits: finder.open ? Find.found(finder.all, line.text, 8) : []
    onHitsChanged: { finder.at = 0; finder.rest = pointer.point.scenePosition; finder.meant = false }
    // (a result that comes under a pointer that rests there isn't picked by it: it has to move)
    property point rest
    property bool meant: false
    signal chosen(var hit)
    signal shut()

    function show(typed) {
        if (!finder.pages.length) sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" pages --json #pages')
        finder.all = Find.all(finder.c, finder.pages)
        finder.open = true
        line.text = typed || ""
        line.activate()
    }
    function hide() { if (!finder.open) return; finder.open = false; finder.shut() }
    function choose(i) { const h = finder.hits[i]; if (!h) return; finder.hide(); finder.chosen(h) }
    RiceShell { id: sh; onNewData: (source, data) => { try { finder.pages = JSON.parse(String(data["stdout"] || "[]")) } catch (e) { } disconnectSource(source); if (finder.open) finder.all = Find.all(finder.c, finder.pages) } }

    visible: plate.opacity > 0
    MouseArea { anchors.fill: parent; enabled: finder.open; onClicked: finder.hide(); onWheel: event => event.accepted = true }
    Rectangle {
        id: plate
        width: finder.ui.d(660)
        height: inside.height + finder.ui.d(24)
        anchors.horizontalCenter: parent.horizontalCenter
        y: finder.ui.d(finder.open ? 96 : 82)
        radius: finder.ui.d(28)
        color: C.mix(finder.ui.pal.surfaceLowest, finder.ui.pal.surfaceHigh, 0.35)
        border { width: 1; color: finder.ui.rim }
        opacity: finder.open ? 1 : 0
        enabled: finder.open
        clip: true
        Behavior on opacity { NumberAnimation { duration: Tokens.base } }
        Behavior on y { NumberAnimation { duration: Tokens.base; easing.type: Easing.OutCubic } }
        Behavior on height { enabled: finder.open; NumberAnimation { duration: Tokens.fast; easing.type: Easing.OutCubic } }
        MouseArea { anchors.fill: parent }
        HoverHandler { id: pointer; onPointChanged: if (!finder.meant && Math.hypot(point.scenePosition.x - finder.rest.x, point.scenePosition.y - finder.rest.y) > 3) finder.meant = true }
        Column {
            id: inside
            x: finder.ui.d(12); y: finder.ui.d(12)
            width: parent.width - 2 * x
            spacing: finder.ui.d(4)
            Field {
                id: line
                width: parent.width
                pal: finder.ui.pal
                ui: finder.ui.k * 1.35
                keeps: true
                placeholder: "Find anything: dark mode, bigger text, transparent…"
                onEntered: finder.choose(finder.at)
                onCancelled: finder.hide()
                onGaveKeys: event => {
                    const n = finder.hits.length, by = event.key === Qt.Key_Down || event.key === Qt.Key_Tab ? 1 : -1
                    if (n) finder.at = Math.max(0, Math.min(n - 1, finder.at + by))
                    Qt.callLater(() => { if (finder.open) line.activate() })
                }
            }
            Item { width: 1; height: finder.ui.d(4) }
            Repeater {
                model: finder.hits
                Press {
                    id: hit
                    required property var modelData
                    required property int index
                    ui: finder.ui
                    focusStop: false
                    label: modelData.name
                    line: modelData.line
                    width: inside.width; height: finder.ui.d(52)
                    radius: finder.ui.d(16)
                    readonly property bool pointed: hovered && finder.meant
                    onPointedChanged: if (pointed) finder.at = index
                    onPressed: finder.choose(index)
                    Rectangle { anchors.fill: parent; radius: hit.radius; color: finder.at === hit.index ? finder.ui.g2 : "transparent"; Behavior on color { ColorAnimation { duration: Tokens.fast } } }
                    Sym { id: sign; anchors { left: parent.left; leftMargin: finder.ui.d(16); verticalCenter: parent.verticalCenter } ui: finder.ui; text: hit.modelData.icon || "tune" }
                    Label { id: name; anchors { left: sign.right; leftMargin: finder.ui.d(14); verticalCenter: parent.verticalCenter } ui: finder.ui; size: 16; weight: Font.DemiBold; text: hit.modelData.name; width: Math.min(implicitWidth, hit.width * 0.55) }
                    Label { anchors { left: name.right; leftMargin: finder.ui.d(16); right: parent.right; rightMargin: finder.ui.d(16); verticalCenter: parent.verticalCenter } ui: finder.ui; size: 14.5; dim: true; text: hit.modelData.where || "A place"; horizontalAlignment: Text.AlignRight }
                }
            }
            Label {
                visible: !finder.hits.length
                x: finder.ui.d(16)
                width: inside.width - 2 * x
                height: finder.ui.d(40)
                ui: finder.ui; dim: true; size: 15
                text: line.text.trim() ? "Nothing like that here. Try one word, or a simpler one." : "Any word you'd use for it. What's in Settings is found too."
            }
        }
    }
}
