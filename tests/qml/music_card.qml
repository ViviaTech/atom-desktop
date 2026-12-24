import QtQuick
import QtQuick.Window
import Rice

// The desk's music card (MediaCard.qml from THIS file's folder) at rest and under the pointer, for tests/test_desk_music.py:
// a picture of each, and where its words and controls are.
//   qml6 <folder>/music_card.qml -- <folder for the pictures> <cover picture>
Window {
    id: win
    readonly property var args: Qt.application.arguments.slice(Qt.application.arguments.indexOf("--") + 1)
    width: 460; height: 130
    visible: true
    color: "#203040"
    RicePalette { id: pal }
    QtObject {
        id: music
        property string track: "Lo-fi beats to relax to"
        property string artist: "Night Garden, with a longer name than fits beside the buttons"
        property string artUrl: win.args[1] ? "file://" + win.args[1] : ""
        property real length: 200
        property real position: 80
        property bool playing: true
        property bool canPrev: true
        property bool canNext: true
        property bool canToggle: true
        function prev() {}
        function next() {}
        function toggle() {}
    }
    MediaCard { id: card; anchors.fill: parent; anchors.margins: 10; pal: pal; m: music }
    function find(item, name) {
        if (item.objectName === name) return item
        for (const c of item.children) { const f = find(c, name); if (f) return f }
        return null
    }
    function say(what) {
        const t = find(card, "title"), k = find(card, "keys")
        const at = i => { const p = i.mapToItem(win.contentItem, 0, 0); return [Math.round(p.x), Math.round(p.y), Math.round(i.width), Math.round(i.height)] }
        console.warn("music", JSON.stringify({ what: what, title: at(t), cut: t.truncated, keys: at(k), keysShown: k.visible ? k.opacity : 0 }))
        win.contentItem.grabToImage(r => { r.saveToFile(win.args[0] + "/" + what + ".png"); if (what === "rest") { card.hovered = true; under.start() } else Qt.quit() })
    }
    Timer { interval: 900; running: true; onTriggered: win.say("rest") }
    Timer { id: under; interval: 900; onTriggered: win.say("pointed") }
    Timer { interval: 20000; running: true; onTriggered: { console.warn("music: timed out"); Qt.quit() } }
}
