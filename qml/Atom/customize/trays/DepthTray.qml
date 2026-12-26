pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Atom
import Rice
import ".."
import "../places/rows.js" as R
import "../rows"

// Under the picture on a widget that can stand in it: what of the picture is in front of it, each way as it would look (the pieces of the picture,
// atom/depth.py apart). Before there are any: what it takes to get them, or how far that is.
Item {
    id: tray
    required property Ui ui
    required property Here c
    required property var host
    readonly property string id: { const a = tray.host.at; if (a[0] === "desktop" && a[1]) tray.last = a[1]; return a[0] === "desktop" && a[1] || tray.last }
    property string last: ""                    // (it's on its way out: the one it was about)
    readonly property string path: "desk." + tray.id + ".depth"
    readonly property var option: tray.c.option(tray.path) || ({ of: [], name: "" })
    readonly property var widget: tray.c.widgets.find(w => w.id === tray.id) || null
    readonly property var pieces: tray.c.pieces
    readonly property int cuts: Math.max(0, tray.pieces.length - 1)
    readonly property string value: { const v = tray.c.get(tray.path) || "auto"; return v === "auto" && !tray.c.depthOn ? "front" : v }       // (without the effect nothing does by itself)
    readonly property var now: tray.host.among
    // the first piece in front of it, each way (cuts + 1: none). By itself: where it stood last by itself, or nothing's in front
    function at(way) { return way === "front" ? tray.cuts + 1 : way === "far" ? 1 : way === "nearest" ? tray.cuts : way === "behind" ? Math.floor(tray.cuts / 2) + 1 : tray.alone[tray.id + tray.c.shown.image] || tray.cuts + 1 }
    property var alone: ({})
    readonly property int stands: tray.value === "auto" && tray.now && tray.cuts ? tray.now.at : 0
    onStandsChanged: if (tray.stands) tray.alone = Object.assign({}, tray.alone, { [tray.id + tray.c.shown.image]: tray.stands })
    // (two of them are the same where the picture has less than three splits)
    readonly property var ways: tray.c.answers(tray.option).filter(a => a[0] === tray.value || !(a[0] === "nearest" && tray.cuts < 3 || a[0] === "far" && tray.cuts < 2))
    readonly property var note: {
        const c = tray.c, d = c.depth || {}, busy = tray.cuts ? null : R.depth(c, true)
        if (busy) return busy
        if (!c.sees) return R.note("get", "layers", "It can stand behind what's near in the picture", "Atom finds what's near and what's far with a small model that runs on this computer. It's " + ((d.modelMB || 0) + (d.runtimeMB || 0)) + " MB, once.", [R.act("Get it", "download", "It goes on while you do something else.", "depthGet", { strong: true })])
        if (tray.pieces.length === 1) return R.note("one", "layers", "Nothing stands out in this picture", "All of it is about as far away, so it's in front here. In another one it can stand behind what's near.")
        return tray.cuts ? null : R.note("soon", "layers", "Taking the picture apart", "What's near and what's far is found once for each picture.")
    }
    // the pieces are made once somebody looks
    readonly property string lacks: tray.c.sees && !tray.pieces.length && tray.c.shown.image ? String(tray.c.shown.image) : ""
    onLacksChanged: tray.ask()
    Component.onCompleted: tray.ask()
    function ask() { if (tray.lacks) asking.restart() }
    Timer { id: asking; interval: 500; onTriggered: if (tray.lacks && tray.enabled) tray.host.run("depthApart") }

    height: head.height + (tray.note ? says.height : line.height)
    TrayHead {
        id: head
        ui: tray.ui
        name: tray.option.name || ""
        PushChip {
            visible: tray.cuts > 0
            ui: tray.ui; quiet: true
            icon: tray.host.aside ? "crop_landscape" : "view_in_ar"; text: tray.host.aside ? "From the front" : "From the side"
            line: tray.host.aside ? "See it as it will be." : "See how deep it stands."
            onPressed: tray.host.look(tray.id, !tray.host.aside)
        }
    }
    NoteRow { id: says; y: head.height; width: Math.min(tray.width, tray.ui.d(760)); visible: !!tray.note; ui: tray.ui; c: tray.c; host: tray.host; spec: tray.note || ({}) }
    Rectangle { id: shape; width: Math.max(1, (tray.width - (tray.ways.length - 1) * line.spacing) / Math.max(1, tray.ways.length)); height: line.height; radius: tray.ui.d(18); visible: false; layer.enabled: true }
    Row {
        id: line
        y: head.height
        height: tray.ui.d(182)
        visible: !tray.note
        spacing: tray.ui.d(12)
        Repeater {
            model: tray.note ? [] : tray.ways
            Press {
                id: one
                required property var modelData
                readonly property int from: tray.at(one.modelData[0])
                ui: tray.ui
                on: tray.value === modelData[0]
                width: shape.width; height: line.height
                radius: tray.ui.d(18)
                label: modelData[1]
                line: "In front of it: " + modelData[1].toLowerCase() + (modelData[0] === "auto" ? ". Where that looks meant, in each picture." : ".")
                Accessible.role: Accessible.RadioButton
                Accessible.checked: on
                onPressed: { if (modelData[0] === "auto" && !tray.c.depthOn) tray.host.run("depthGet"); tray.c.set(tray.path, modelData[0]) }
                Item {
                    id: pic
                    anchors.fill: parent
                    layer.enabled: true
                    layer.smooth: true
                    layer.effect: MultiEffect { maskEnabled: true; maskSource: shape; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                    Rectangle { anchors.fill: parent; color: "#000000" }
                    component Piece: Image { anchors.fill: parent; fillMode: Image.PreserveAspectCrop; sourceSize.width: 640; asynchronous: true; mipmap: true }
                    Repeater { model: tray.pieces; Piece { required property var modelData; source: modelData.url; opacity: one.lit || one.on ? 0.5 : 0.35; Behavior on opacity { NumberAnimation { duration: Tokens.base } } } }
                    Label { visible: !!tray.widget && tray.widget.thing.clock === true; anchors.horizontalCenter: parent.horizontalCenter; y: tray.ui.d(24); ui: tray.ui; wide: true; size: Math.min(74, one.width / tray.ui.d(1) * 0.32); weight: 760; text: Region.time(new Date()); color: "#ffffff" }
                    Sym { visible: !!tray.widget && tray.widget.thing.clock !== true; anchors.horizontalCenter: parent.horizontalCenter; y: tray.ui.d(26); ui: tray.ui; size: 84; text: tray.widget ? tray.widget.thing.icon || "widgets" : ""; color: "#ffffff"; font.variableAxes: ({ FILL: 0, wght: 200 }) }
                    Repeater { model: tray.pieces.slice(one.from); Piece { required property var modelData; source: modelData.url } }
                    Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: parent.height * 0.45; gradient: Gradient { GradientStop { position: 0; color: "transparent" } GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.6) } } }
                }
                Label { anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: tray.ui.d(13) } ui: tray.ui; weight: Font.DemiBold; text: one.modelData[1]; color: "#ffffff" }
                Rectangle { anchors { fill: parent; margins: one.on ? -tray.ui.d(2.5) : 0 } radius: one.radius + (one.on ? tray.ui.d(2.5) : 0); color: "transparent"; border { width: one.on ? tray.ui.d(2.5) : 1; color: one.on ? tray.ui.lens : one.lit ? C.alpha(tray.ui.ink, 0.5) : tray.ui.rim } }
            }
        }
    }
}
