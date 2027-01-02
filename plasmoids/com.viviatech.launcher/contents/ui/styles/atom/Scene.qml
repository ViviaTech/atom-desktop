import QtQuick
import Atom
import Rice

// Atom's scene, under everything: the launcher's backdrop (Atom Backdrop, the power page's too), pulled a
// little out of focus as the launcher opens (a slow zoom, picture styles only: KWin's live blur can't be scaled), a
// game's art (always sharp, uniform across every material) while a game has the focus, a gradient from the top edge
// under the top bar, one from the bottom under the hints and a shade on the left under the caption; matte's grain over it all. (No light round the whole
// atom in the focus's colour since the lab's round 5: the user found it too much while choosing; that colour lives in
// the core.)
Item {
    id: scene
    required property var stage

    Backdrop {
        id: bd
        anchors.fill: parent
        window: scene.stage
        pal: scene.stage.rice      // (the real frost and wallpaper: the backdrop is the screen's)
        origin: scene.stage.rippleOrigin
        radius: !glass || scene.stage.bgO >= 0.999 ? -1 : reach * scene.stage.bgO
        opacity: !glass ? (scene.stage.priming && scene.stage.phase === "closed" ? 0.0015 : scene.stage.bgO)
                        : (scene.stage.priming && scene.stage.phase === "closed" ? 0 : 1)
        veil: 0
        visible: !shelf.covers              // (nothing of it shows under a game's art)
        room: scene.stage.gap
        lensCenter: scene.stage.atomAt
        lensRadius: scene.stage.page === "home" ? scene.stage.d(scene.stage.rings.core * 0.483) * scene.stage.atomK : 0
        grained: false
        also: scene.stage.finderShapes
        transform: Scale {
            origin.x: scene.stage.atomAt.x; origin.y: scene.stage.atomAt.y
            xScale: bd.glass ? 1 : 1 + 0.04 * scene.stage.pullT; yScale: xScale
        }
    }

    // a game's art while a game has the focus, the Steam way (the user, 2026-11-23: Yakuza 0's was zoomed until its
    // characters were cut): the whole picture at its own proportions across the width, from the top, fading into the
    // scene at its bottom; always sharp across every page and every launcher material (never blurred by material). Two slots: a new picture loads into
    // the hidden one and fades in once it's ready; a slot still fading out is never given a new picture (it'd pop):
    // the newest waits for it. Each slot's fade mask is a lightweight single-pass shader layer made once per picture.
    Item {
        id: art
        anchors.fill: parent
        opacity: scene.stage.bgO
        readonly property string want: scene.stage.focusItem && scene.stage.focusItem.hero ? scene.stage.focusItem.hero : ""
        property int shown: -1              // the slot in view (-1: none)
        property string waiting: ""         // a picture for a slot still fading out
        readonly property real dpr: scene.stage.devicePixelRatio || 1
        function slotItem(i) { return i === 0 ? s0 : s1 }
        function retarget() {
            const w = art.want
            if (!w) { art.shown = -1; art.waiting = ""; return }
            for (let i = 0; i < 2; i++) {
                const s = art.slotItem(i)
                if (String(s.source) === w) { art.shown = i; art.waiting = ""; return }
            }
            const k = art.shown === 0 ? 1 : art.shown === 1 ? 0 : (s0.level <= s1.level ? 0 : 1), other = art.slotItem(k)
            if (other.level > 0.004) { art.waiting = w; return }      // it must go first (the shown one stays meanwhile)
            other.assign(w); art.shown = k; art.waiting = ""
        }
        onWantChanged: art.retarget()
        function settled(i) {               // slot i has faded out: a waiting picture can go in it
            if (!art.waiting || art.slotItem(i).level > 0.004) return
            const w = art.waiting; art.waiting = ""
            if (w !== art.want) return
            art.slotItem(i).assign(w); art.shown = i
        }
        component Slot: Image {
            id: im
            required property int slot
            property bool everReady: false
            function assign(url) {
                im.everReady = false
                im.source = url
                if (im.status === Image.Ready) im.everReady = true
            }
            onStatusChanged: if (im.status === Image.Ready) im.everReady = true
            readonly property bool on: art.shown === im.slot && (im.status === Image.Ready || im.everReady)
            property real level: im.on ? 1 : 0
            Behavior on level { NumberAnimation { duration: Tokens.ms(460); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmMove } }
            onLevelChanged: if (im.level <= 0.004) art.settled(im.slot)
            opacity: im.level
            visible: im.level > 0.004
            x: 0; y: 0
            width: parent.width
            // its own proportions across the width
            height: im.implicitWidth > 0 ? Math.round(im.width * im.implicitHeight / im.implicitWidth) : 0
            fillMode: Image.Stretch
            asynchronous: true
            cache: true
            retainWhileLoading: true
            smooth: true
            sourceSize.width: Math.round(parent.width * art.dpr)
            layer.enabled: im.visible && im.source != ""
            layer.effect: fadeEffect
        }
        Component {
            id: fadeEffect
            ShaderEffect { fragmentShader: "artfade.frag.qsb" }
        }
        Slot { id: s0; slot: 0 }
        Slot { id: s1; slot: 1 }
        readonly property real level: Math.max(s0.level, s1.level)
        // subtle veil that keeps text readable over dark-theme game art (off on light themes so art stays vivid
        // and white game logos stay legible; identical across every launcher material)
        Rectangle {
            anchors.fill: parent
            readonly property real alpha: scene.stage.look.light ? 0 : 0.24
            color: C.alpha(scene.stage.look.surfaceLowest, alpha)
            opacity: art.level
            visible: opacity > 0.004 && alpha > 0
        }
    }

    // the Games page's: its art over its own reflection, with the shades it needs (the ones below are the other pages')
    ShelfScene {
        id: shelf
        anchors.fill: parent
        stage: scene.stage
        want: scene.stage.focusItem && scene.stage.focusItem.shelf && !scene.stage.finder ? scene.stage.focusItem.shelf : null
        side: scene.stage.sceneSide
        // looked at from where the pointer is, or from the tile the keys are on
        gaze: scene.stage.input !== "pointer" ? Qt.point(scene.stage.gazeX, 0)
            : Qt.point(M.clamp(scene.stage.pointerLast.x / Math.max(1, width) * 2 - 1, -1, 1), M.clamp(scene.stage.pointerLast.y / Math.max(1, height) * 2 - 1, -1, 1))
        opacity: shown * scene.stage.bgO
    }
    readonly property real own: 1 - shelf.shown

    // a gradient from the top edge (the top bar's ground) and a shade on the left (the caption's)
    // (on a light theme with game art, the flat veil above is off so the hero stays vivid; keep the top band strong
    // enough for the top bar and date, and ease the left shade slightly so the art breathes)
    readonly property real lightGame: scene.stage.look.light ? art.level : 0
    Rectangle {
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        height: scene.stage.d(250)
        opacity: scene.stage.topO * (scene.stage.finder ? 0 : 1) * scene.own
        visible: opacity > 0.004
        gradient: Gradient {
            GradientStop { position: 0; color: C.alpha(scene.stage.look.surfaceLowest, M.lerp(0.78, 0.84, scene.lightGame)) }
            GradientStop { position: 0.45; color: C.alpha(scene.stage.look.surfaceLowest, M.lerp(0.38, 0.48, scene.lightGame)) }
            GradientStop { position: 1; color: C.alpha(scene.stage.look.surfaceLowest, 0) }
        }
    }
    Rectangle {
        anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.left: parent.left
        width: parent.width * 0.5
        opacity: scene.stage.bgO * scene.own
        visible: opacity > 0.004
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: C.alpha(scene.stage.look.surfaceLowest, M.lerp(0.55, 0.46, scene.lightGame)) }
            GradientStop { position: 1; color: C.alpha(scene.stage.look.surfaceLowest, 0) }
        }
    }
    // and along the bottom, under the hints, while they show
    Rectangle {
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: scene.stage.d(190)
        opacity: scene.stage.topO * (scene.stage.finder || !scene.stage.keysShown || shelf.want ? 0 : 1)
        visible: opacity > 0.004
        Behavior on opacity { enabled: scene.stage.phase === "open"; NumberAnimation { duration: Tokens.ms(260) } }
        gradient: Gradient {
            GradientStop { position: 0; color: C.alpha(scene.stage.look.surfaceLowest, 0) }
            GradientStop { position: 0.3; color: C.alpha(scene.stage.look.surfaceLowest, 0.16) }
            GradientStop { position: 0.65; color: C.alpha(scene.stage.look.surfaceLowest, 0.6) }
            GradientStop { position: 1; color: C.alpha(scene.stage.look.surfaceLowest, 0.74) }
        }
    }
    // matte's grain, last (it dithers the bands of a blurred picture; sampled sharp); not over the Games page's art
    Image {
        anchors.fill: parent
        visible: bd.grainy
        source: visible ? bd.grain : ""
        fillMode: Image.Tile
        smooth: false
        opacity: scene.own * bd.grainAlpha * (scene.stage.priming && scene.stage.phase === "closed" ? 0.0015 : scene.stage.bgO)
    }
}
