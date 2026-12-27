pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Atom
import Atom.Native
import Rice
import "stage.js" as Space

// The desktop in space: every layer of this screen a plane of its own, drawn from KWin's live streams of the windows that are on it
// (Atom.Native WindowPicture) over the wallpaper's own file, and moved together from pose to pose (stage.js). At home it lies exactly
// where the desktop is, so what comes and goes is the desktop itself. While it's up the desktop's window does without its wallpaper
// (Shell.posed; the desk applet does it), else it would hide the layer under it. Another screen's desktop can take its place in the picture
// (`shown`): as large as it fits, without the icons on it, since that one keeps its wallpaper.
Item {
    id: stage
    required property Window window
    required property string screenName
    required property RicePalette pal
    property string shown: stage.screenName     // the screen in the picture: this one, or another picked on it
    property RicePalette shownPal: stage.pal
    property bool wanted: false
    property string pose: "home"
    property string picked: ""                  // the layer a place is about
    property string about: ""                   // the place itself ("fonts" are seen on a window)
    property string greet: ""                   // what's seen instead of the desktop: "boot", "login", "splash", "lock" (Greets)
    property bool bare: false                   // nothing lies under it
    required property Here c
    property string hot: ""                     // the one pointed at
    property rect room                          // what's free for the desktop beside a sheet
    property rect free                          // ...and between the names, while the layers are apart
    property var close: null                    // ...and close by, at the taskbar (stage.js close())
    property real corner: 40
    required property Ui ui
    property bool home: true                    // nothing of it shows: the desktop itself does
    property var marks: []                      // what can be pressed on it: [{ layer, id, name, x, y, w, h }], in the screen's own measure
    property string part: ""                    // the one you're in, of the layer picked
    property var ring: ({ line: 2.5, color: "#ffffff" })
    signal pressed(string layer, string part)
    signal asked(string layer, string part, point at)       // the right button (`at`: in the window)
    signal pointed(string layer, string part)
    signal turned(int by)                       // the wheel
    property string movable: ""                 // the layer whose parts can be picked up: lifted, then moved until it's dropped (in the window's coordinates)
    signal lifted(string part, point at)
    signal moved(point at)
    signal dropped(point at)
    signal kept()

    // ---- the windows there are ----
    KWinScript { name: "atom-customize-" + stage.screenName; source: Qt.resolvedUrl("../../../atom/js/windows.js"); running: stage.wanted || !stage.home }
    property var list: null
    Connections { target: Bus; function onMessage(topic, data) { if (topic === "windows") { stage.list = data; if (Shell.debug) console.warn("ATOM customize windows", JSON.stringify(data)) } } }
    readonly property var scr: ({ name: stage.screenName, x: stage.window.x, y: stage.window.y, w: stage.width, h: stage.height })
    readonly property var there: {
        const s = Array.prototype.slice.call(Qt.application.screens).find(x => x && x.name === stage.showing)
        return stage.own || !s ? stage.scr : { name: s.name, x: s.virtualX, y: s.virtualY, w: s.width, h: s.height }
    }
    readonly property var layers: stage.own ? Space.sort(stage.list || [], stage.scr) : Space.sortOther(stage.list || [], stage.there, stage.scr)

    // ---- which screen's it is ----
    property string showing: stage.screenName
    readonly property bool own: stage.showing === stage.screenName
    // how large a px of it is in the picture
    readonly property real k: (stage.now ? stage.now.k : 1) * Math.min(stage.width / stage.there.w, stage.height / stage.there.h)
    property real veil: 1
    property real aside: 0                      // px: it comes in from the side that screen stands on
    onShownChanged: { if (stage.up && stage.wanted) dip.restart(); else { dip.stop(); stage.veil = 1; stage.aside = 0; stage.showing = stage.shown } }
    onShowingChanged: if (Shell.pictured) Shell.pictured = stage.showing
    function atX(name) { const s = Array.prototype.slice.call(Qt.application.screens).find(x => x && x.name === name); return s ? s.virtualX : 0 }
    SequentialAnimation {
        id: dip
        // (the one that was there stays, dimmed, until the other's pictures have come)
        NumberAnimation { target: stage; property: "veil"; to: 0.4; duration: stage.ui.ms(110); easing.type: Easing.OutCubic }
        ScriptAction { script: { stage.aside = stage.ui.d(70) * Math.sign(stage.atX(stage.shown) - stage.atX(stage.showing)); stage.showing = stage.shown } }
        PauseAnimation { duration: 90 }
        ParallelAnimation {
            Glide { ui: stage.ui; target: stage; property: "veil"; to: 1; of: 560 }
            Glide { ui: stage.ui; target: stage; property: "aside"; to: 0; of: 560 }
        }
    }

    // ---- it takes the desktop's place once it has all of its pictures, and gives it back ----
    // What's there first is the desktop, spot for spot, so nothing is seen to change; it lifts off in the same breath. Only then does the
    // desktop under it do without its wallpaper, and the launcher and a panel come up for their layers (Page `shows`): nobody sees those.
    property int waiting: 0                     // streams with no picture yet
    readonly property bool ready: stage.list !== null && wall.status !== Image.Loading && stage.waiting <= 0
    property bool up: false                     // it stands in for the desktop
    function rise() {
        if (!stage.wanted || stage.up) return
        late.stop()
        stage.fresh = true
        stage.up = true
        stage.home = false
        bare.restart()
        settled.restart()
        stage.follow()
    }
    property bool fresh: false                  // it has only just lifted off: what's round it waits until it's out of the way
    Timer { id: settled; interval: stage.ui.ms(140); onTriggered: stage.fresh = false }
    property string had: ""                     // what was open over the desktop when it was asked for: "launcher", or nothing
    onReadyChanged: if (stage.ready) stage.rise()
    onWantedChanged: {
        if (stage.wanted) { stage.home = false; late.restart(); if (stage.up) stage.follow() }
        else stage.follow()
    }
    Timer { id: late; interval: 1200; onTriggered: stage.rise() }                   // (what hasn't come by then comes when it does)
    Timer { id: bare; interval: 40; onTriggered: if (stage.up) { Shell.posed = stage.screenName; Shell.pictured = stage.showing } }
    function land() {                           // the desktop gets its wallpaper back, then this goes
        Shell.posed = Shell.pictured = ""
        leave.restart()
    }
    Timer { id: leave; interval: 120; onTriggered: { if (stage.wanted) return; stage.up = false; stage.list = null; stage.home = true } }
    Component.onCompleted: { stage.now = Object.assign(stage.poseOf("home"), { away: 0, cutL: 0, cutT: 0, cutR: stage.width, cutB: stage.height, plate: 1, panel: 1, panelX: 0, panelY: 0 }); if (stage.wanted) { stage.home = false; late.restart() } }
    Component.onDestruction: if (Shell.posed === stage.screenName) Shell.posed = Shell.pictured = ""

    // ---- from pose to pose ----
    function poseOf(name) { return Space.pose(name, { w: stage.width, h: stage.height, bare: stage.bare, close: stage.close, free: { l: stage.free.left, t: stage.free.top, r: stage.free.right, b: stage.free.bottom }, room: { x: stage.room.x, y: stage.room.y, w: stage.room.width, h: stage.room.height } }) }
    property var now: null                      // the pose it's in, with `away`: 0 at home, 1 lifted off (corners, shadows, what's around it), and how far off each layer stands
    property var speed: ({})
    property var aim: null
    readonly property real away: stage.now ? stage.now.away || 0 : 0
    readonly property bool apart: stage.up && (stage.pose === "all" || stage.pose === "side")
    readonly property string stands: stage.wanted && stage.up ? stage.pose : "home"
    readonly property bool turning: flow.running && stage.swings && !stage.near      // it's seen to turn: nothing on it can be aimed at
    property bool near: true
    property bool swings: false                 // (all of it moves, not one layer that comes nearer because it's pointed at)
    onTurningChanged: if (!stage.turning) hand.again()
    // (once all of what changed with it has: the place, its room, what's picked)
    function turn() { if (stage.up) later.restart() }
    Timer { id: later; interval: 0; onTriggered: stage.follow() }
    onPoseChanged: stage.turn()
    onPickedChanged: stage.turn()
    onHotChanged: stage.turn()
    onBareChanged: stage.turn()
    onAmongChanged: { if (stage.among) stage.stood_ = stage.among; stage.turn() }
    onRoomChanged: if (stage.pose !== "home") stage.turn()
    onFreeChanged: if (stage.pose === "all") stage.turn()
    onCloseChanged: if (stage.pose === "bar") stage.turn()
    function follow() {
        if (!stage.up) return
        const p = stage.stands, aim = Object.assign(stage.poseOf(p), { away: p === "home" ? 0 : 1 })
        for (const l of Space.LAYERS) aim[l] = Space.depth(l, p, stage.picked, stage.hot) * 100
        for (let i = 1; i <= 3; i++) aim["piece" + i] = p === "deep" ? Space.piece(i) * 100 : 0
        aim.among = p === "deep" && stage.among ? Space.among(stage.among.at) * 100 : 0
        const cut = p === "bar" && stage.close || { l: 0, t: 0, r: stage.width, b: stage.height }
        Object.assign(aim, { cutL: cut.l, cutT: cut.t, cutR: cut.r, cutB: cut.b })
        const panel = Space.panel(p, stage.picked, stage.panelBox, stage.width, stage.height)
        Object.assign(aim, { plate: Space.plate(p, stage.picked), panel: panel.k, panelX: panel.x, panelY: panel.y })
        stage.swings = Space.swings(stage.aim, aim) || stage.turning
        stage.aim = aim
        if (!(stage.ui.pace > 0)) { stage.speed = {}; stage.now = aim; stage.near = true; flow.stop(); return stage.arrived() }
        flow.start()
    }
    // where the panel that's up stands on this screen (Shell.sheets)
    readonly property var panelBox: { const r = Shell.sheets[stage.screenName]; return r ? { x: r.x - stage.scr.x, y: r.y - stage.scr.y, w: r.width, h: r.height } : null }
    onPanelBoxChanged: if (stage.picked === "panels" && stage.pose === "open") stage.turn()
    function arrived() { if (!stage.wanted && stage.up) stage.land() }
    FrameAnimation {
        id: flow
        // (a frame that took long is no reason to skip ahead: it goes on from where it was seen last)
        onTriggered: {
            const to = Space.glide(stage.now, stage.speed, stage.aim, Math.min(0.034, flow.frameTime) * stage.ui.pace * (stage.wanted ? 1 : 1.5), stage.wanted ? 1 : 4)
            stage.speed = to.speed
            stage.now = to.at
            stage.near = to.near
            if (to.there) { flow.stop(); stage.arrived() }
        }
    }
    // ---- the whole of it leans a little to where the pointer is: depth you can feel. Still where things are dragged precisely ----
    property point nod: Qt.point(0, 0)          // the lean it's going to, in degrees
    property real nodX: 0
    property real nodY: 0
    readonly property bool leans: stage.up && stage.wanted && stage.ui.pace > 0 && ["all", "side", "open", "near", "deep"].indexOf(stage.pose) >= 0
    function lean(x, y) { stage.nod = stage.leans ? Qt.point(-(y / stage.height - 0.5) * 4, (x / stage.width - 0.5) * 5) : Qt.point(0, 0) }
    onLeansChanged: if (!stage.leans) stage.nod = Qt.point(0, 0)
    FrameAnimation {
        id: nods
        running: Math.abs(stage.nod.x - stage.nodX) + Math.abs(stage.nod.y - stage.nodY) > 0.01
        onTriggered: {
            const by = 1 - Math.exp(-4.4 * Math.min(0.034, nods.frameTime))
            stage.nodX += (stage.nod.x - stage.nodX) * by
            stage.nodY += (stage.nod.y - stage.nodY) * by
        }
    }
    readonly property var stood: stage.now ? Object.assign({}, stage.now, { nodX: stage.nodX * stage.away, nodY: stage.nodY * stage.away }) : null

    // ---- the picture in its pieces, far to near (atom/depth.py apart), and one of the desktop's widgets among them ----
    property var pieces: []                     // [{ url, t }], the first is the back
    property var among: null                    // { id, entry, lines, at: the first piece that stands in front of it }
    property var stood_: null                   // (the last one, on its way out)
    readonly property bool deep: stage.wanted && stage.up && stage.pose === "deep"
    component Deep: Plane {
        id: deep
        property real most: 1
        wants: stage.deep ? deep.most : 0
        shows: opacity > 0
    }

    // ---- around it: the wallpaper, blurred, under a veil ----
    Item {
        anchors.fill: parent
        opacity: stage.up ? 1 : 0
        Rectangle { anchors.fill: parent; color: stage.pal.surfaceLowest }
        Image { anchors.fill: parent; source: stage.pal.values._glassFull ? "file://" + stage.pal.values._glassFull : ""; fillMode: Image.Stretch; asynchronous: true }
        Rectangle { anchors.fill: parent; color: stage.pal.light ? "#ffffff" : stage.pal.surfaceLowest; opacity: 0.56 }
    }

    component Plane: Item {
        id: plane
        required property string which
        property bool shows: opacity > 0 || !stage.up        // (a hidden picture never comes, and it's waited for)
        readonly property bool guest: plane.which === "launcher" || plane.which === "panels"        // (comes up for the picture alone)
        readonly property bool mine: stage.own || plane.guest || plane.which === "pointer"       // (this screen's, whatever screen is shown)
        readonly property var m: stage.stood ? Space.fitted(Space.matrix(stage.stood, (stage.stood[plane.which] || 0) / 100 * stage.stood.lift, stage.width, stage.height), stage.width, stage.height, plane.width, plane.height) : null
        readonly property real k: Math.min(stage.width / plane.width, stage.height / plane.height)       // (how much of its size that is)
        width: plane.mine ? stage.width : stage.there.w
        height: plane.mine ? stage.height : stage.there.h
        property real wants: plane.guest && (stage.fresh || !stage.up) && stage.had !== plane.which ? 0.004 : Space.light(plane.which, stage.stands, stage.picked, stage.hot, stage.up ? "" : stage.had)
        opacity: plane.wants
        Behavior on opacity { enabled: stage.up; NumberAnimation { duration: stage.ui.ms(stage.wanted ? 420 : 200); easing.type: Easing.InOutQuad } }
        visible: plane.shows
        readonly property var parts: stage.marks.filter(q => q.layer === plane.which)
        property var solid: []                  // what else is seen on it: [{ x, y, w, h }]
        // where it is once nothing moves and nothing's pointed at: what's aimed at is found there, or a layer would slip away from the pointer as it lights
        function rests() {
            const to = stage.aim
            return to ? Space.fitted(Space.matrix(Object.assign({}, to, { nodX: stage.nodX * to.away, nodY: stage.nodY * to.away }), Space.depth(plane.which, stage.stands, stage.picked, "") * to.lift, stage.width, stage.height), stage.width, stage.height, plane.width, plane.height) : null
        }
        transform: Matrix4x4 {
            matrix: plane.m ? Qt.matrix4x4(...plane.m) : Qt.matrix4x4()
        }
    }
    // the sheet of glass a layer lies on while they're apart; the one pointed at glows
    component Pane: Rectangle {
        id: pane
        property bool wall: false
        anchors.fill: parent
        radius: stage.corner / parent.k
        color: pane.wall ? "transparent" : Qt.rgba(1, 1, 1, stage.pal.light ? 0.2 : 0.05)
        border { width: pane.wall ? 0 : 2; color: stage.pal.light ? Qt.rgba(0, 0, 0, 0.12) : Qt.rgba(1, 1, 1, 0.16) }
        antialiasing: true
        opacity: stage.apart ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: stage.ui.ms(420) } }
        Item {
            anchors.fill: parent
            opacity: stage.pose === "all" && stage.hot === pane.parent.which ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: stage.ui.ms(240) } }
            RectangularShadow { visible: !pane.wall; anchors.fill: parent; radius: pane.radius; blur: 90; color: C.alpha(stage.pal.primary, 0.2) }
            Rectangle { anchors.fill: parent; radius: pane.radius; color: "transparent"; antialiasing: true; border { width: 5; color: stage.ring.color } }
        }
    }
    // what a thing that's lifted out throws on what's under it
    component Under: RectangularShadow {
        property bool shows: stage.pose === "open"
        blur: 120
        offset.y: 60
        color: Qt.rgba(0, 0, 0, 0.5)
        opacity: shows && stage.wanted ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: stage.ui.ms(420) } }
    }
    // what KWin's blur makes of the wallpaper, where it's asked for
    component Soft: Image {
        required property RicePalette of
        visible: false
        source: of.values._glassFull ? "file://" + of.values._glassFull : ""
        asynchronous: true
        layer.enabled: true
    }
    Soft { id: soft; of: stage.pal; width: stage.width; height: stage.height }
    Soft { id: softThere; of: stage.shownPal; width: stage.there.w; height: stage.there.h }
    component Blurred: Shape {
        id: bl
        required property var modelData         // { x, y, width, height, radius }, on the screen
        property bool mine: true
        x: modelData.x; y: modelData.y; width: modelData.width; height: modelData.height
        preferredRendererType: Shape.CurveRenderer
        // (the launcher and the panels let go of theirs bit by bit as they close, which is nothing to see here)
        property bool guest: false
        opacity: bl.guest && stage.up && !stage.wanted ? 0 : 1
        Behavior on opacity { enabled: stage.wanted; NumberAnimation { duration: stage.ui.ms(420) } }
        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillItem: bl.mine ? soft : softThere
            fillTransform: PlanarTransform.fromTranslate(-bl.modelData.x, -bl.modelData.y)
            PathRectangle { width: bl.modelData.width; height: bl.modelData.height; radius: bl.modelData.radius }
        }
    }
    // What a window of an app wears: KWin draws it under the window (pkg/atom-glass), so it isn't in its picture
    component Worn: Item {
        id: worn
        required property var modelData
        x: modelData.x; y: modelData.y; width: modelData.w; height: modelData.h
        property real corner: 14
        Blurred { visible: glass.blurs; mine: stage.own; modelData: ({ x: worn.modelData.x, y: worn.modelData.y, width: worn.width, height: worn.height, radius: worn.corner }); x: 0; y: 0 }
        Glass {
            id: glass
            anchors.fill: parent
            radius: worn.corner
            material: Prefs.material(stage.shownPal, "windows")
            pal: stage.shownPal
            screenSize: Qt.size(stage.there.w, stage.there.h)
            screenPos: Qt.point(worn.modelData.x, worn.modelData.y)
            rimAlpha: 0; sheen: 0; lift: 0
        }
    }
    // the stream of the window that stands at `r` ({ x, y, w, h }) in a layer, for others to show a piece of (Bench.qml): { x, y, picture }.
    // `pictures` says they changed
    property int pictures: 0
    function pictureOf(layer, r) {
        let best = null, off = 24                   // (KWin's rounding, a window on its way: never another one)
        for (let i = 0; i < planes.count; i++) {
            const p = planes.itemAt(i)
            for (let n = p && p.which === layer ? p.lives.count - 1 : -1; n >= 0; n--) {
                const l = p.lives.itemAt(n), d = l ? Math.abs(l.x - r.x) + Math.abs(l.y - r.y) + Math.abs(l.width - r.w) + Math.abs(l.height - r.h) : off
                if (d < off) { best = l; off = d }
            }
        }
        return best
    }
    // ---- one of them in someone's hand (DeskBench): its picture and its ring go along; dropped, they stay till its window is there ----
    property var held: null                     // { part, win: its window, dx, dy: how far from where that is, x, y, off: it won't stay }
    property var lines: []                      // what it's in line with: [{ x } or { y }]
    property var ghost: null                    // where one that isn't there yet would go: { x, y, w, h }
    function carry(part, from, to, off) {
        const win = stage.held && stage.held.part === part ? stage.held.win : stage.windowOf("desktop", from)
        stage.held = { part: part, win: win, dx: to.x - from.x, dy: to.y - from.y, x: to.x, y: to.y, off: off }
    }
    function letGo(now) { if (now) stage.held = null; else landed.restart() }
    Timer { id: landed; interval: 2500; onTriggered: stage.held = null }
    function windowOf(layer, box) {             // (the smallest that has all of it)
        const has = stage.layers[layer].filter(w => w.x <= box.x + 2 && w.y <= box.y + 2 && w.x + w.w >= box.x + box.w - 2 && w.y + w.h >= box.y + box.h - 2 && (w.w < stage.there.w || w.h < stage.there.h))
        return has.length ? has.sort((a, b) => a.w * a.h - b.w * b.h)[0].id : ""
    }
    function spotOn(layer, x, y) { for (let i = 0; i < planes.count; i++) { const p = planes.itemAt(i); if (p && p.which === layer && p.m) return Space.spot(p.m, x, y) } return null }
    function spotAt(layer, x, y) { for (let i = 0; i < planes.count; i++) { const p = planes.itemAt(i); if (p && p.which === layer && p.m) return Space.under(p.m, x, y) } return null }

    // a window's stream, where that window is
    component Live: Item {
        id: live
        required property string key
        property var list: []
        property var at: ({ x: 0, y: 0, w: 1, h: 1 })
        readonly property var now: live.list.find(w => w.id === live.key) || null
        onNowChanged: {
            if (!live.now) return
            if (stage.held && stage.held.win === live.key && landed.running && (live.now.x !== live.at.x || live.now.y !== live.at.y)) stage.held = null
            live.at = live.now
        }
        readonly property bool mine: !!stage.held && stage.held.win === live.key
        readonly property alias picture: stream
        x: at.x + (mine ? stage.held.dx : 0); y: at.y + (mine ? stage.held.dy : 0); width: at.w; height: at.h
        opacity: mine && stage.held.off ? 0.35 : !live.counted || !stage.up ? 1 : 0.004      // (one that comes later fades in; at 0 it wouldn't come)
        Behavior on opacity { enabled: stage.up; NumberAnimation { duration: stage.ui.ms(240) } }
        WindowPicture {
            id: stream
            anchors.fill: parent
            nodeId: ask.nodeId
            onReadyChanged: live.count()
        }
        CastRequest { id: ask; uuid: live.key }
        // (its smaller copies, for a clean picture when it's tilted)
        ShaderEffectSource { anchors.fill: parent; sourceItem: stream; hideSource: true; mipmap: true; smooth: true; live: true }
        property bool counted: false
        function count() { if (live.counted && stream.ready) { live.counted = false; stage.waiting-- } }
        Component.onCompleted: { if (live.now) live.at = live.now; live.counted = true; stage.waiting++; stage.pictures++ }
        Component.onDestruction: { if (live.counted) stage.waiting--; stage.pictures++ }
    }

    // ---- the layers, far to near ----
    readonly property bool cuts: stage.away > 0 && !!stage.now && (stage.now.cutL > 0.5 || stage.now.cutT > 0.5 || stage.now.cutR < stage.width - 0.5 || stage.now.cutB < stage.height - 0.5)
    Item {
        id: seen                                // (close by, only a piece of it is)
        anchors.fill: parent
        visible: false
        layer.enabled: stage.cuts
        Rectangle { x: stage.now ? stage.now.cutL : 0; y: stage.now ? stage.now.cutT : 0; width: stage.now ? stage.now.cutR - x : 0; height: stage.now ? stage.now.cutB - y : 0; radius: stage.corner * Math.min(1, stage.away); antialiasing: true }
    }
    Component { id: cutter; MultiEffect { maskEnabled: true; maskSource: seen; maskThresholdMin: 0.5; maskSpreadAtMin: 1 } }
    Item {
        id: scene
        width: parent.width; height: parent.height
        x: stage.aside
        opacity: stage.up ? stage.veil : 0
        layer.enabled: stage.away > 0
        layer.samples: 4
        layer.effect: stage.cuts ? cutter : null

        Plane {
            id: ground
            which: "wall"
            z: -9
            Item {
                anchors.fill: parent
                layer.enabled: stage.away > 0
                layer.mipmap: true
                layer.smooth: true
                layer.effect: MultiEffect { maskEnabled: true; maskSource: corners; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                Image {
                    id: wall
                    anchors.fill: parent
                    source: stage.shownPal.values._wallFit || stage.shownPal.wallpaper ? "file://" + (stage.shownPal.values._wallFit || stage.shownPal.wallpaper) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    mipmap: true
                }
            }
            Image {                             // (from the side, what's near is a piece of its own)
                anchors.fill: parent
                source: stage.pieces.length ? stage.pieces[0].url : ""
                asynchronous: true
                mipmap: true
                opacity: stage.deep && status === Image.Ready ? 1 : 0
                visible: opacity > 0
                Behavior on opacity { NumberAnimation { duration: stage.ui.ms(stage.deep ? 260 : 420) } }
                layer.enabled: visible
                layer.mipmap: true
                layer.smooth: true
                layer.effect: MultiEffect { maskEnabled: true; maskSource: corners; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
            }
            Rectangle { id: corners; anchors.fill: parent; radius: stage.corner * stage.away / ground.k; visible: false; layer.enabled: true }
            Rectangle {                         // (it steps back from what's lifted out)
                anchors.fill: parent
                radius: corners.radius
                color: stage.pal.light ? "#ffffff" : stage.pal.surfaceLowest
                opacity: stage.wanted && stage.up && stage.lifting ? 0.42 : 0
                Behavior on opacity { NumberAnimation { duration: stage.ui.ms(420) } }
            }
            Pane { wall: true }
        }
        Repeater {
            model: stage.about === "desktop" ? stage.pieces.slice(1, 4) : []
            Deep {
                id: piece
                required property var modelData
                required property int index
                which: "piece" + (index + 1)
                z: index - 8
                Image {
                    anchors.fill: parent
                    source: piece.modelData.url
                    asynchronous: true
                    layer.enabled: true
                    layer.mipmap: true
                    layer.smooth: true
                    layer.effect: MultiEffect { maskEnabled: true; maskSource: corners; maskThresholdMin: 0.5; maskSpreadAtMin: 1; shadowEnabled: true; shadowColor: "#000000"; shadowOpacity: 0.55; shadowBlur: 1; blurMax: 40; shadowHorizontalOffset: 14 }
                }
            }
        }
        Deep {
            id: middle
            which: "among"
            z: (stage.stood_ ? stage.stood_.at : 1) - 9.5
            readonly property var box: stage.stood_ ? stage.stood_.entry.box : null
            Loader {
                anchors.fill: parent
                active: middle.shows && !!stage.stood_
                sourceComponent: WidgetView {
                    still: true
                    NowPlaying { id: plays }
                    desk: ({ pal: stage.shownPal, now: new Date(), weather: stage.c.weather, player: plays, theme: stage.c.stand ? stage.c.stand.theme || "" : "", screen: { name: stage.showing, w: stage.there.w, h: stage.there.h, scale: 1 } })
                    entry: stage.stood_.entry
                    lines: stage.stood_.lines
                }
            }
            Rectangle {                         // round the one you're in, as on the desktop
                readonly property real out: 8 / Math.max(0.2, stage.k)
                visible: !!middle.box
                x: middle.box ? middle.box.x - out : 0; y: middle.box ? middle.box.y - out : 0
                width: middle.box ? middle.box.w + 2 * out : 0; height: middle.box ? middle.box.h + 2 * out : 0
                radius: 16 + out
                color: "transparent"
                border { width: stage.ring.line / Math.max(0.2, stage.k); color: stage.ring.color }
            }
        }
        Repeater {
            id: planes
            model: ["desktop", "taskbar", "windows", "launcher", "panels", "pointer"]
            Plane {
                id: one
                required property string modelData
                which: modelData
                Pane {}
                readonly property alias lives: lives
                readonly property var there: stage.layers[one.modelData] || []
                onThereChanged: streams.sync(one.there.map(w => w.id))
                Component.onCompleted: streams.sync(one.there.map(w => w.id))
                KeyedList { id: streams }       // (a window that moves keeps its stream)
                // What it holds: at its own size, but the launcher a plate and the panel looked at larger (stage.js)
                readonly property bool plate: one.modelData === "launcher" && holds.k < 0.999
                solid: one.modelData === "launcher" ? [{ x: holds.x, y: holds.y, w: one.width * holds.k, h: one.height * holds.k }]
                     : one.modelData === "panels" ? (stage.panelBox ? [{ x: holds.x + stage.panelBox.x * holds.k, y: holds.y + stage.panelBox.y * holds.k, w: stage.panelBox.w * holds.k, h: stage.panelBox.h * holds.k }] : [])
                     : one.modelData === "windows" ? (stage.samples ? stage.sampleAt ? [stage.sampleAt] : [] : one.there)
                     : one.modelData === "pointer" ? [{ x: one.width / 2 - stage.arrowSize / 2, y: one.height / 2 - stage.arrowSize / 2, w: stage.arrowSize, h: stage.arrowSize }] : []
                Under { visible: one.modelData === "launcher"; x: holds.x; y: holds.y; width: one.width * holds.k; height: one.height * holds.k; radius: cut.radius * holds.k; shows: stage.pose === "open" && stage.picked === "launcher" }
                Item {
                    id: holds
                    readonly property real k: !stage.now ? 1 : one.modelData === "launcher" ? stage.now.plate : one.modelData === "panels" ? stage.now.panel : 1
                    readonly property var at: one.modelData === "launcher" ? Space.plateAt(k, one.width, one.height) : one.modelData === "panels" && stage.now ? { x: stage.now.panelX, y: stage.now.panelY } : { x: 0, y: 0 }
                    width: one.width; height: one.height
                    transformOrigin: Item.TopLeft
                    x: at.x; y: at.y; scale: k
                    opacity: one.modelData === "windows" && stage.samples ? 0 : 1
                    Behavior on opacity { enabled: stage.up; NumberAnimation { duration: stage.ui.ms(260) } }
                    layer.enabled: one.plate
                    layer.mipmap: true
                    layer.smooth: true
                    layer.effect: MultiEffect { maskEnabled: true; maskSource: cut; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                    Under {
                        readonly property var r: one.modelData === "panels" ? stage.panelBox : null
                        visible: !!r
                        x: r ? r.x : 0; y: r ? r.y : 0; width: r ? r.w : 0; height: r ? r.h : 0
                        radius: 30
                        shows: stage.pose === "open" && stage.picked === "panels"
                    }
                    Repeater { model: Shell.blurs.filter(b => b.layer === one.modelData && b.screen === (one.mine ? stage.screenName : stage.showing)).reduce((all, b) => all.concat(b.shapes), []); delegate: Blurred { mine: one.mine; guest: one.guest } }
                    Repeater { model: one.modelData === "windows" ? stage.layers.windows : []; delegate: Worn {} }
                    Item {                      // (what reaches into a corner of the screen is rounded with it)
                        anchors.fill: parent
                        layer.enabled: one.modelData === "taskbar" && stage.away > 0 && !stage.apart
                        layer.mipmap: true
                        layer.smooth: true
                        layer.effect: MultiEffect { maskEnabled: true; maskSource: corners; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                        Repeater { id: lives; model: streams; delegate: Live { list: one.there } }
                    }
                }
                Rectangle { id: cut; width: one.width; height: one.height; radius: 34 / Math.max(0.2, holds.k) * Math.min(1, (1 - holds.k) / 0.2); visible: false; layer.enabled: one.modelData === "launcher" }
                Loader { active: one.modelData === "windows" && (stage.samples || sampled.at > 0); sourceComponent: sample; opacity: sampled.at; Rise { id: sampled; ui: stage.ui; up: one.modelData === "windows" && stage.samples } }
                Loader { active: one.modelData === "pointer" && one.wants > 0; anchors.centerIn: parent; sourceComponent: arrow }
                Repeater {                      // where one would go, and what it's in line with
                    model: one.modelData === "desktop" ? stage.lines : []
                    Rectangle {
                        required property var modelData
                        readonly property bool upright: modelData.x !== undefined
                        readonly property real thin: Math.max(1, stage.ring.line * 0.6 / Math.max(0.2, stage.k))
                        x: upright ? modelData.x - thin / 2 : 0; y: upright ? 0 : modelData.y - thin / 2
                        width: upright ? thin : one.width; height: upright ? one.height : thin
                        color: stage.ring.color
                        opacity: 0.6
                    }
                }
                Rectangle {
                    readonly property var g: one.modelData === "desktop" ? stage.ghost : null
                    visible: !!g
                    x: g ? g.x : 0; y: g ? g.y : 0; width: g ? g.w : 0; height: g ? g.h : 0
                    radius: 24
                    color: C.alpha(stage.pal.primary, 0.3)
                    border { width: 3; color: stage.pal.primary }
                }
                Repeater {          // round what's pointed at, and round the one you're in
                    model: one.parts
                    Rectangle {
                        id: mark
                        required property var modelData
                        readonly property bool in_: stage.picked === one.which && stage.part === modelData.id
                        readonly property bool lit: stage.hot === one.which && stage.over === modelData.id
                        readonly property real out: 8 / Math.max(0.2, stage.k)
                        readonly property bool held: !!stage.held && stage.held.part === modelData.id && one.which === stage.movable
                        x: (held ? stage.held.x : modelData.x) - out; y: (held ? stage.held.y : modelData.y) - out; width: modelData.w + 2 * out; height: modelData.h + 2 * out
                        radius: (modelData.r || 16) + out
                        color: "transparent"
                        border { width: stage.ring.line / Math.max(0.2, stage.k); color: stage.ring.color }
                        opacity: stage.wanted && stage.up ? mark.held && stage.held.off ? 0.2 : mark.in_ || mark.held ? 1 : mark.lit ? 0.6 : 0 : 0
                        Behavior on opacity { NumberAnimation { duration: stage.ui.ms(200) } }
                    }
                }
            }
        }
        // ---- what you see before the desktop, over it ----
        Plane {
            id: greets
            which: "greet"
            wants: stage.greet && stage.wanted && stage.up ? 1 : 0
            visible: opacity > 0
            Item {
                anchors.fill: parent
                layer.enabled: greets.visible
                layer.mipmap: true
                layer.smooth: true
                layer.effect: MultiEffect { maskEnabled: true; maskSource: corners; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                Loader { id: posted; property string which: "lock"; anchors.fill: parent; active: greets.visible; sourceComponent: Greets { c: stage.c; pal: stage.shownPal; which: posted.which } }
            }
        }
    }

    // ---- a window to look at: on the places that are about one, and where there's none while the layers are apart ----
    readonly property bool lifting: stage.pose === "open" || stage.pose === "near"
    readonly property bool samples: ["windows", "motion", "fonts", "sounds"].indexOf(stage.about) >= 0 || stage.apart && stage.list !== null && stage.layers.windows.length === 0
    property bool words: false
    property var sampleAt: null                 // (where it is)
    onGreetChanged: if (stage.greet) posted.which = stage.greet
    onAboutChanged: if (stage.about) stage.words = stage.about === "fonts"
    Component {
        id: sample
        Item {
            id: shown
            readonly property real u: Math.min(1, stage.there.w / 1500, stage.there.h / 860)
            readonly property var at: ({ x: 420 * stage.there.w / 2226, y: 150 * stage.there.h / 1252, w: frame.width, h: frame.height })
            Binding { target: stage; property: "sampleAt"; value: shown.at }
            Item {
                width: frame.width; height: frame.height
                x: shown.at.x + frame.pulled * 90 * shown.u; y: shown.at.y + frame.gone * (stage.there.h - shown.at.y - frame.height / 2)
                scale: frame.grown
                opacity: frame.seen
                transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.08 * frame.bent, 0, 0.08 * frame.bent * frame.height, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }
                RectangularShadow { anchors.fill: parent; radius: frame.corner; blur: stage.lifting ? 120 : 70; offset.y: stage.lifting ? 60 : 26; color: Qt.rgba(0, 0, 0, stage.lifting ? 0.5 * frame.shade : 0.75 * frame.shade) }
                Worn { modelData: shown.at; x: 0; y: 0; corner: frame.corner }
                ExampleWindow { id: frame; c: stage.c; pal: stage.shownPal; u: shown.u; words: stage.words }
            }
        }
    }
    // ---- the pointer, large ----
    readonly property real arrowSize: (stage.about === "pointer" ? 380 : 250) * Math.min(stage.width / 2226, stage.height / 1252)
    Component {
        id: arrow
        Image {
            readonly property var it: ((stage.c.pointer || {}).pictures || {}).arrow || null
            width: stage.arrowSize; height: width
            Behavior on width { NumberAnimation { duration: stage.ui.ms(420); easing.type: Easing.OutCubic } }
            source: it ? "file://" + (it.large || it.file) : ""
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
            mipmap: true
            layer.enabled: status === Image.Ready
            layer.smooth: true
            layer.effect: MultiEffect { autoPaddingEnabled: true; shadowEnabled: true; shadowColor: Qt.rgba(0, 0, 0, 0.45); shadowBlur: 1; blurMax: 48; shadowVerticalOffset: 24 }
        }
    }

    // ---- the hand on it ----
    property string over: ""                    // the part pointed at
    function at(x, y) {
        const list = [], front = stage.greet && greets.m ? Space.under(greets.m, x, y) : null
        if (front && front.x >= 0 && front.x <= greets.width && front.y >= 0 && front.y <= greets.height) return { layer: "greet", part: "" }
        for (let i = planes.count - 1; i >= 0; i--) { const p = planes.itemAt(i); if (p && p.m && p.opacity > 0.2 && p.wants > 0.2) list.push({ layer: p.which, m: p.rests(), w: p.width, h: p.height, parts: p.parts, solid: p.solid }) }
        if (stage.now) list.push({ layer: "wall", m: ground.rests(), w: ground.width, h: ground.height, parts: [] })
        return Space.hit(list, x, y)
    }
    MouseArea {
        id: hand
        anchors.fill: parent
        enabled: stage.up && stage.wanted
        hoverEnabled: true
        cursorShape: stage.over || hand.on && stage.apart ? Qt.PointingHandCursor : Qt.ArrowCursor
        property bool on: false
        property bool missed: false             // it moved while the picture turned
        property var rolledTo: null             // where the pointer was when the wheel lit a layer: that one stays lit till the pointer goes elsewhere
        function look(x, y) {
            if (hand.rolledTo) { if (Math.hypot(x - hand.rolledTo.x, y - hand.rolledTo.y) < stage.ui.d(14)) return; hand.rolledTo = null }
            hand.missed = stage.turning
            const at = stage.turning ? null : stage.at(x, y), h = at && at.layer !== "greet" ? at : null
            hand.on = !!h
            stage.over = h ? h.part : ""
            stage.pointed(h ? h.layer : "", stage.over)
        }
        function again() { if (hand.missed && hand.containsMouse && !hand.pressed) hand.look(hand.mouseX, hand.mouseY) }
        property var grip: null                 // the part pressed, where it can be picked up
        property bool off: false                // ...and it has been
        property point from
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: event => { const h = stage.movable && !stage.turning && event.button === Qt.LeftButton ? stage.at(event.x, event.y) : null; hand.off = false; hand.from = Qt.point(event.x, event.y); hand.grip = h && h.part && h.layer === stage.movable ? h : null }
        onPositionChanged: event => {
            if (!hand.pressed || !hand.grip) return look(event.x, event.y)
            const at = hand.mapToItem(null, event.x, event.y)
            if (hand.off) stage.moved(at)
            else if (Math.hypot(event.x - hand.from.x, event.y - hand.from.y) > 9) { hand.off = true; stage.lifted(hand.grip.part, hand.mapToItem(null, hand.from.x, hand.from.y)); stage.moved(at) }
        }
        onReleased: event => { if (hand.off) stage.dropped(hand.mapToItem(null, event.x, event.y)) }
        onCanceled: { if (hand.off) stage.kept(); hand.off = false }
        onExited: { hand.on = hand.missed = false; hand.rolledTo = null; stage.over = ""; stage.pointed("", "") }
        onClicked: event => { if (hand.off) { hand.off = false; return } if (Math.hypot(event.x - hand.from.x, event.y - hand.from.y) > 9) return; hand.press(event) }
        function press(event) {
            const h = hand.rolledTo && stage.apart && stage.hot ? { layer: stage.hot, part: "" } : stage.at(event.x, event.y)
            if (h && h.layer === "greet") return
            if (event.button === Qt.RightButton) stage.asked(h ? h.layer : "", h ? h.part : "", hand.mapToItem(null, event.x, event.y))
            else stage.pressed(h ? h.layer : "", h ? h.part : "")
        }
        // (one layer at a time, however fast it rolls: a stick or a touchpad sends a stream of it)
        property real rolled: 0
        property double rolledAt: 0
        onWheel: event => {
            if (Date.now() - hand.rolledAt < 170) return
            hand.rolled += event.angleDelta.y
            if (Math.abs(hand.rolled) < 120) return
            const by = hand.rolled > 0 ? 1 : -1
            hand.rolled = 0
            hand.rolledAt = Date.now()
            if (stage.apart) { hand.rolledTo = Qt.point(event.x, event.y); stage.over = "" }
            stage.turned(by)
        }
    }
}
