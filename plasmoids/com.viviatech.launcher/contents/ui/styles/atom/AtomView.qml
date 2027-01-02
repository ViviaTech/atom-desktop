import QtQuick
import Atom
import Rice
import "Layout.js" as L

// The atom: rings round a core, a lens on the focus, each ring's name above its slot.
// Focus: the keys and a pad turn the ring you're on (the focus stays at the slot, 9 o'clock) and step between rings.
// The pointer picks an item where it is (mode "pointer": the lens travels to it along the ring, nothing turns) AT ONCE
// (the user, 2026-11-23: "it should be snappy"), unless it's flung across the atom (faster than 1.6 px/ms over the
// last 80 ms: then the item it slows down on), and only on a real move (not items sliding under a still pointer, nor
// right after a turn); items take the pointer 16 px round themselves. The wheel turns the ring UNDER the pointer, and
// the item that lands under it takes the focus. The first key after the pointer turns its pick to the slot. A ring you
// leave keeps its item (Apps' actions are for the app you left).
// The rings are drawn as the setting launcher.rings says: a wave (Wave.qml: the loop round the focus is the lens), or soft light
// (Haze.qml: its angle to the lens lights every ring; the lens is a circle with a dot that orbits it slowly, breathing; a fine beam
// runs from the core to the focus). Home, Apps and the search are this same view: its measures are Layout.js's (RINGS), never a page's own.
Item {
    id: av      // (not `view`: the rings have a `view` property, and `view: view` in a delegate binds it to itself)
    required property var stage
    property var shells: []                 // from the core out: Layout.js shell() or lone()
    readonly property var m: stage.rings    // the measures (Layout.js RINGS)
    readonly property bool waves: m.loop > 0
    property color tint: rice.primary       // the focus's colour (the page reads it off its icon)
    readonly property var rice: stage.look
    readonly property real itemBoost: av.stage.atomItemBoost || 1
    readonly property real coreBoost: av.stage.atomCoreBoost || 1
    readonly property real outerReach: L.atomOuterReach(av.shells, av.m, av.itemBoost)
    readonly property real k: av.stage.atomRadius / Math.max(1, av.stage.d(Math.max(av.m.reach, av.outerReach)))
    function d(px) { return stage.d(px) }
    readonly property real cx: stage.atomAt.x
    readonly property real cy: stage.atomAt.y
    anchors.fill: parent

    property int at: 0
    property string mode: "slot"
    readonly property Item ring: (rep.count, rep.itemAt(at))
    readonly property int ringCount: rep.count
    readonly property var focusItem: ring ? ring.focusItem : null
    property int hint: -1                   // an item of the ring you're on to point out (its name in the caption is under the pointer)
    signal launched(var item)
    signal options(var item, Item delegate)

    // the lens: an angle (deg, clockwise from 3 o'clock) and a radius, so it glides along the rings; on springs, heading
    // where its item WILL be, so a turning ring never drags it behind
    readonly property real lensTarget: ring && mode === "pointer" && ring.picked >= 0 ? ring.restAngle(ring.picked) : 180
    Spring { id: lensA; to: av.lensTarget; angle: true; stiffness: 20 }
    readonly property real lensAngle: lensA.value
    Spring { id: lensRS; to: av.ring ? av.ring.restR : 0; stiffness: 20; epsilon: 0.1 }
    readonly property real lensRA: lensRS.value
    // where the lens sits
    readonly property real lensX: cx + lensRA * Math.cos(lensAngle * Math.PI / 180)
    readonly property real lensY: cy + lensRA * Math.sin(lensAngle * Math.PI / 180)

    // the pointer: only real moves count, never right after a turn; a fling waits until it slows
    property double lastMove: 0
    property double quietUntil: 0
    readonly property real flingSpeed: 1.6          // px/ms
    property var trail: [null, null, null, null, null, null, null, null]   // its recent places, a ring: { x, y, t }
    property int trailAt: 0
    property var aim: null                  // { ri, i }: the item under a flung pointer, picked once it slows
    HoverHandler {
        enabled: av.visible && av.stage.phase !== "closed"
        onPointChanged: {
            const now = Date.now(), p = point.position, was = av.trail[av.trailAt]
            if (!was || Math.abs(p.x - was.x) + Math.abs(p.y - was.y) <= 1) {      // (its first place: the page appeared under it)
                av.trail[av.trailAt] = { x: p.x, y: p.y, t: was ? was.t : 0 }
                return
            }
            av.lastMove = now
            av.trailAt = (av.trailAt + 1) % av.trail.length
            av.trail[av.trailAt] = { x: p.x, y: p.y, t: now }
            if (av.aim) av.aimCheck()
        }
    }
    Timer { id: aimTimer; interval: 40; onTriggered: av.aimCheck() }
    // every opening starts with no pointer history (the last session's places made the first one look like a move)
    Connections {
        target: av.stage
        function onPhaseChanged() {
            if (av.stage.phase !== "opening") return
            av.trail = [null, null, null, null, null, null, null, null]; av.trailAt = 0
            av.aim = null; aimTimer.stop(); av.lastMove = 0
        }
    }
    function speed() {          // over the last 80 ms (the newest place to the oldest one that recent)
        const now = Date.now(), n = trail.length, last = trail[trailAt]
        if (!last) return 0
        let old = last
        for (let j = 1; j < n; j++) { const q = trail[(trailAt - j + n) % n]; if (!q || now - q.t > 80) break; old = q }
        return old === last ? 0 : Math.hypot(last.x - old.x, last.y - old.y) / Math.max(16, now - old.t)
    }
    function pointed(ri, i) {
        if (Date.now() - lastMove > 120) return         // items sliding under a still pointer: not a pick
        aim = { ri: ri, i: i }
        aimCheck()
    }
    function unpointed(ri, i) { if (aim && aim.ri === ri && aim.i === i) { aim = null; aimTimer.stop() } }
    function aimCheck() {
        if (!aim) return
        const now = Date.now()
        if (now >= quietUntil && (now - lastMove > 40 || speed() < flingSpeed)) { const a = aim; aim = null; aimTimer.stop(); pick(a.ri, a.i) }
        else aimTimer.restart()
    }
    function pick(ri, i) {
        const r = rep.itemAt(ri)
        if (!r || (ri === at && r.picked === i && mode === "pointer")) return
        at = ri; r.picked = i; mode = "pointer"
    }
    function turn(dd) {
        if (!ring) return
        quietUntil = Date.now() + 250
        aim = null
        if (mode === "pointer" && ring.picked >= 0) { ring.bring(); mode = "slot"; return }
        mode = "slot"
        ring.turn(dd)
    }
    // the wheel: turns the ring under the pointer (p, in the view), and what lands under it takes the focus; away from
    // the rings it turns the ring you're on
    function wheelAt(dd, p) {
        if (!p) return turn(dd)
        const dist = Math.hypot(p.x - cx, p.y - cy)
        let hit = -1, best = 1e9
        for (let i = 0; i < rep.count; i++) {
            const r = rep.itemAt(i)
            if (!r) continue
            const g = Math.abs(dist - r.r)
            if (g < (m.loop ? d(m.loop) * k : r.d(r.size) / 2 + d(34) * k) && g < best) { best = g; hit = i }
        }
        const r = hit >= 0 ? rep.itemAt(hit) : null
        if (!r) return turn(dd)
        at = hit
        r.picked = -1
        r.turn(dd)
        const j = r.landingAt(Math.atan2(p.y - cy, p.x - cx) * 180 / Math.PI)
        if (Shell.debug) console.warn("ATOM atom wheel ring", hit, "by", dd, "at", Math.round(p.x), Math.round(p.y), "lands", j)
        if (j >= 0) { r.picked = j; mode = "pointer" } else mode = "slot"
        aim = null; aimTimer.stop()
        quietUntil = Date.now() + 300
    }
    function hop(dd) {
        const t = Math.max(0, Math.min(rep.count - 1, at + dd))
        if (t !== at) stepTo(t)
    }
    // onto a ring as the keys do: what the pointer had picked, there and on the ring left behind, turns to the slot
    function stepTo(t) {
        if (ring) ring.bring()
        at = t
        if (ring) ring.bring()
        mode = "slot"; aim = null
        quietUntil = Date.now() + 250
    }
    function ringAt(i) { rep.count; return rep.itemAt(i) }
    // the focus, to carry to another screen's launcher: the ring you're on and each ring's item
    function save() {
        const idx = []
        for (let i = 0; i < rep.count; i++) { const r = rep.itemAt(i); idx.push(r ? r.focusIndex : 0) }
        return { at: at, idx: idx }
    }
    function restore(f) {
        if (!f || !f.idx) return
        for (let i = 0; i < rep.count && i < f.idx.length; i++) {
            const r = rep.itemAt(i)
            if (r && r.count) r.goTo(Math.min(f.idx[i], r.count - 1))
        }
        at = Math.max(0, Math.min(rep.count - 1, f.at))
        mode = "slot"
    }
    function launch() { if (focusItem) launched(focusItem) }
    // an item of the ring you're on by its name in the caption (Names.qml)
    function launchAt(i) { if (ring && ring.items[i]) launched(ring.items[i]) }
    function optionsAt(i, delegate) {
        if (!ring || !ring.items[i]) return
        if (Shell.debug) console.warn("ATOM atom options", ring.items[i].name)
        options(ring.items[i], delegate)
    }
    function openOptions() { if (ring && focusItem) options(focusItem, ring.focusDelegate) }

    Loader { anchors.fill: parent; active: av.waves; sourceComponent: Component { Item { Wave { view: av; tint: core.tint } } } }
    Core { id: core; view: av; item: av.focusItem; tint: av.tint; bare: av.waves }

    // the beam: a fine line of light from the core's arcs to the focus, along the lens's angle, under the rings
    Item {
        id: beam
        visible: !av.waves && !!av.focusItem && len > 1
        x: av.cx; y: av.cy
        rotation: av.lensAngle
        opacity: M.clamp((av.stage.atomT - 0.55) / 0.3)
        readonly property real from: core.dia / 2 + av.d(34) * av.k
        readonly property real len: av.lensRA - from - lens.dia / 2 - av.d(8) * av.k
        readonly property color hot: av.rice.light ? av.rice.primary : C.mix(av.rice.primary, "#ffffff", 0.4)
        Rectangle {         // its glow
            x: beam.from; y: -height / 2; width: Math.max(0, beam.len); height: av.d(6) * av.k; radius: height / 2
            opacity: av.rice.light ? 0.12 : 0.22
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: C.alpha(av.rice.primary, 0) }
                GradientStop { position: 1; color: av.rice.primary }
            }
        }
        Rectangle {
            x: beam.from; y: -height / 2; width: Math.max(0, beam.len); height: Math.max(1, av.d(1.5) * av.k); radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: C.alpha(av.rice.primary, 0) }
                GradientStop { position: 0.55; color: C.alpha(av.rice.primary, 0.7) }
                GradientStop { position: 1; color: beam.hot }
            }
        }
    }

    Loader { anchors.fill: parent; active: !av.waves; sourceComponent: Component { Item { Haze { view: av } } } }

    Repeater {
        id: rep
        model: av.shells.length
        delegate: Orbit {           // (its own required `index` is the Repeater's)
            readonly property var sh: av.shells[index] || ({})
            view: av
            items: sh.items || []
            radius: L.placeOf(sh, av.m).radius
            size: L.placeOf(sh, av.m).size
            window: sh.window || L.WINDOW
            name: sh.name || ""
            marked: sh.marked ?? -1
            reveal: M.enter(M.clamp((av.stage.atomT - index * 0.09) / 0.82))
            onHovered: i => av.pointed(index, i)
            onUnhovered: i => av.unpointed(index, i)
            onClicked: i => { if (Shell.debug) console.warn("ATOM atom click ring", index, "item", i, "focus ring", av.at); av.aim = null; av.pick(index, i); if (av.at === index) av.launched(items[i]) }
            onRightClicked: (i, dl) => { av.aim = null; av.at = index; picked = i; av.mode = "pointer"; av.options(items[i], dl) }
        }
    }

    // the lens: a ring of light round the focus; a dot orbits its rim slowly, breathing, and runs round it when a new
    // focus lands. The orbit and the breath step from a timer (~30 a second, only while it shows): a looping animation
    // would redraw the whole launcher at the screen's refresh (the rice's rule)
    Item {
        id: lens
        readonly property Item target: av.ring ? av.ring.focusDelegate : null
        Spring { id: diaS; to: (lens.target ? lens.target.lensSize : av.d(66) * av.k * 1.16) + av.d(26) * av.k; stiffness: 20; epsilon: 0.1 }
        readonly property real dia: diaS.value
        width: dia; height: dia
        x: av.lensX - width / 2
        y: av.lensY - height / 2
        opacity: M.clamp((av.stage.atomT - 0.55) / 0.3) * (av.focusItem ? 1 : 0)
        visible: !av.waves
        z: 5
        Rectangle {
            anchors.fill: parent; radius: width / 2; color: "transparent"
            border.width: Math.max(1.4, av.d(1.6) * av.k); border.color: C.alpha(av.rice.fg, 0.88)
        }
        Rectangle {         // its glow (quiet: the focus's colour stays in the core)
            anchors.centerIn: parent; width: parent.width + av.d(12) * av.k; height: width; radius: width / 2; z: -1
            color: "transparent"; border.width: Math.max(2, av.d(6) * av.k); border.color: C.alpha(av.rice.primary, 0.14)
        }
        Item {
            id: orbitDot
            anchors.fill: parent
            property real breath: 1
            Timer {
                interval: 33; repeat: true
                running: Tokens.speed > 0 && !Shell.screensOff && lens.visible && lens.opacity > 0.01 && av.visible && av.stage.phase !== "closed"
                onTriggered: {
                    const t = Date.now()
                    orbitDot.rotation = (t % 16000) / 16000 * 360                               // a turn every 16 s
                    orbitDot.breath = 0.775 - 0.225 * Math.cos(2 * Math.PI * (t % 6400) / 6400)  // .55 .. 1 and back, 6.4 s
                }
            }
            Item {
                id: electron
                anchors.fill: parent
                Rectangle { x: parent.width / 2 - width / 2; y: -height / 2; width: Math.max(3, av.d(8) * av.k); height: width; radius: width / 2; color: av.rice.fg
                            opacity: orbitDot.breath
                            Rectangle { anchors.centerIn: parent; width: parent.width * 2.6; height: width; radius: width / 2; color: C.alpha(av.rice.primary, 0.35); z: -1 } }
                RotationAnimation on rotation { id: run; running: false; from: -200; to: 0; duration: Tokens.ms(900); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
            }
        }
        Connections { target: av; function onFocusItemChanged() { if (av.focusItem) run.restart() } }
    }

    // on a wave: each ring's name beside it, where it begins; not the one you're on (the caption says it). A click goes there
    Repeater {
        model: av.waves ? av.shells.length : 0
        delegate: Text {
            id: tag
            required property int index
            readonly property Item r: (rep.count, rep.itemAt(index))
            readonly property var sh: av.shells[index] || ({})
            readonly property real a: [212, 202, 197][Math.max(0, Math.min(2, sh.at ?? 0))] * Math.PI / 180
            x: av.cx + (r ? r.r : 0) * Math.cos(a) - av.d(30) * av.k - width
            y: av.cy + (r ? r.r : 0) * Math.sin(a) - av.d(8) * av.k - height / 2
            visible: !sh.unnamed && opacity > 0.01
            text: sh.name || ""
            property real overArt: av.focusItem && av.focusItem.hero ? 1 : 0          // a game's art is behind it: on a plate then
            Behavior on overArt { NumberAnimation { duration: Tokens.ms(300) } }
            color: C.mix(av.rice.fgDim, av.rice.fg, tagAt.containsMouse ? 1 : overArt)
            style: Text.Raised
            styleColor: C.alpha(av.rice.surfaceLowest, 0.72)
            font.family: Tokens.font.ui; font.weight: Font.DemiBold
            font.pixelSize: Math.max(11, av.d(15) * av.k * av.itemBoost); font.letterSpacing: av.d(0.3) * av.k * av.itemBoost
            opacity: M.clamp((av.stage.atomT - 0.55) / 0.3) * (r ? 1 - r.lit : 0)
            Rectangle { z: -1; anchors.fill: parent; anchors.leftMargin: -av.d(11) * av.k; anchors.rightMargin: anchors.leftMargin; anchors.topMargin: -av.d(5) * av.k; anchors.bottomMargin: anchors.topMargin
                        radius: height / 2; color: C.alpha(av.rice.surfaceLowest, 0.62); opacity: tag.overArt; visible: opacity > 0.01 }
            MouseArea { id: tagAt; anchors.fill: parent; anchors.margins: -av.d(12) * av.k; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: av.stepTo(tag.index) }
        }
    }
    // on soft light: each ring's name, over its slot item as it shows, the active one's over its lens
    Repeater {
        model: av.waves ? 0 : av.shells.length
        delegate: Text {
            required property int index
            readonly property Item r: (rep.count, rep.itemAt(index))
            // clear of whatever is under the label (the slot's item, a neighbour the dock moved there, and the lens +
            // its orbiting electron so the dot never clips the ring's name at 12 o'clock)
            readonly property real clear: {
                if (!r || !av.visible || opacity <= 0.01) return 0
                const lx = av.cx - r.r, half = width / 2 + av.d(6) * av.k
                const lensReach = lens.dia / 2 + av.d(10) * av.k
                let reach = 0
                const take = (x, y, h) => { if (Math.abs(x - lx) < half + h && y - h < av.cy) reach = Math.max(reach, av.cy - (y - h)) }
                for (const n of r.shown()) take(n.x + n.width / 2, n.y + n.height / 2, n.width * n.shownScale / 2)
                if (av.at === index && lens.opacity > 0.01) take(av.lensX, av.lensY, lensReach)
                return reach + av.d(10) * av.k
            }
            x: Math.max(av.cx - av.stage.layout.atomLeft, av.cx - (r ? r.r : 0) - width / 2)
            y: av.cy - clear - height
            visible: !av.shells[index]?.unnamed
            text: r ? r.name : ""
            color: av.at === index ? av.rice.fg : av.rice.fgDim
            style: Text.Raised
            styleColor: C.alpha(av.rice.surfaceLowest, 0.72)
            font.family: Tokens.font.ui; font.weight: Font.DemiBold
            font.pixelSize: Math.max(11, av.d(14.5) * av.k * av.itemBoost); font.letterSpacing: av.d(0.6) * av.k * av.itemBoost
            opacity: M.clamp((av.stage.atomT - 0.55) / 0.3)
            Behavior on color { ColorAnimation { duration: Tokens.ms(300) } }
        }
    }
}
