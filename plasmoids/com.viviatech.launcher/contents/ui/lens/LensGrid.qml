import QtQuick
import QtQuick.Effects
import Atom
import Rice

// A shelf of pictures on a LensPage (the Games page's library): rounded tiles in rows, each row in the middle (a flex box: its
// owner's `plan` says how many across and how big); they fade out at the bottom (and at the top once scrolled); one without a
// picture draws `plain` (it reads its item as parent.it). The shelf is ONE place for the focus that walks itself (a Focusable
// region): the keys move a tile at a time and it scrolls a row at a time to keep it in sight; the pointer picks the tile it's on
// (nothing scrolls under it), which then has what can be done with it on it (`does`). Its owner keeps the index (index, moved(i))
// and says what a tile shows.
Item {
    id: sg
    required property Item host
    property var list: []
    property int index: 0
    property string fkey: "grid"
    property string act: Words.use(false)
    property var thumbOf: function (it) { return it.thumb }
    property var tagOf: function (it) { return it.name || "" }
    signal moved(int i)
    signal activated(var it)
    signal menu(var it, Item at)            // a right click on a tile
    property var plan: ({ cols: 1, tileW: 100, tileH: 50, gap: 10 })        // (the launcher's styles/atom/Layout.js, shelf())
    property int pixels: 360                // how wide its pictures are decoded
    property Component plain: null
    property Component does: null           // what the pointer can do with the tile it's on, drawn over it (parent.it, parent.card)
    property real arrival: 1                // 0 .. 1: its rows come up, one after the other
    readonly property bool hovering: hoverIdx >= 0
    readonly property var lk: host.look
    readonly property alias focusRegion: region
    function d(px) { return host.d(px) }

    readonly property real gap: plan.gap
    readonly property int cols: plan.cols
    readonly property real tileW: plan.tileW
    readonly property real tileH: plan.tileH
    readonly property real cellW: tileW + gap
    readonly property real cellH: tileH + gap
    readonly property real start: (width - cols * cellW + gap) / 2           // where its whole rows start
    readonly property real edge: d(20)      // (room round it for the tile in focus and its ring)
    readonly property int fullRows: Math.max(1, Math.floor((grid.height + gap) / cellH))
    readonly property real grown: 1 + d(14) / Math.max(1, tileW)            // the tile in focus (by as much whatever its size: its ring fits the gap)
    function inRow(r) { return Math.max(0, Math.min(cols, list.length - r * cols)) }
    function rowX(r) { return start + (cols - inRow(r)) * cellW / 2 }        // where row r starts: the last one stands in the middle
    function tileX(i) { return rowX(rowOf(i)) + (i % cols) * cellW }
    function across(i) { return list.length ? (tileX(i) + tileW / 2) / Math.max(1, width) : 0.5 }
    // the tile of row r that's nearest x
    function nearest(r, x) { return r * cols + Math.max(0, Math.min(inRow(r) - 1, Math.round((x - tileW / 2 - rowX(r)) / cellW))) }
    property int hoverIdx: -1
    property string scrollMode: "idle"      // "idle" | "reveal" | "wheel" | "drag"
    property bool syncingScroll: false
    property bool clampingScroll: false
    function urlOf(p) { return !p ? "" : /^[a-z]+:\//.test(p) ? p : "file://" + p }
    function tileItem(i) { const t = grid.itemAtIndex(i); return t ? t.card : null }
    function rowOf(i) { return Math.floor(i / sg.cols) }
    readonly property int rows: Math.ceil(list.length / cols)
    function maxScrollY() { return Math.max(0, (rows - fullRows) * cellH) }     // (a row at a time: the first in sight is always whole)
    function isTileSafe(i) {
        if (i < 0 || i >= sg.list.length || grid.height <= 0) return false
        const top = rowOf(i) * sg.cellH - grid.contentY
        return top >= -sg.d(2) && top + sg.tileH <= sg.fullRows * sg.cellH
    }
    function tileAtGrid(mx, my, requireSafe) {
        if (!sg.list.length || my < 0 || my >= grid.height) return -1
        const cy = my + grid.contentY, row = Math.floor(cy / sg.cellH)
        if (row < 0 || row >= sg.rows || cy - row * sg.cellH > sg.tileH) return -1
        const x = mx - rowX(row), col = Math.floor(x / sg.cellW)
        if (col < 0 || col >= inRow(row) || x - col * sg.cellW > sg.tileW) return -1
        const i = row * sg.cols + col
        if (i < 0 || i >= sg.list.length) return -1
        if (requireSafe && !isTileSafe(i)) return -1
        return i
    }
    Rectangle { id: tileMask; width: sg.tileW; height: sg.tileH; radius: sg.d(14); visible: false; layer.enabled: true }    // (every tile's corners)
    Item {
        id: view
        x: -sg.edge
        width: sg.width + 2 * sg.edge
        height: sg.height
        clip: true
        // the tiles fade out at the bottom (more below) and just at the top (scrolled)
        layer.enabled: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: fade; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
        Rectangle {
            id: fade
            anchors.fill: parent
            visible: false
            layer.enabled: true
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 1 - M.clamp(grid.contentY / (sg.cellH * 0.25))) }
                GradientStop { position: Math.min(0.3, sg.edge * 0.9 / Math.max(1, view.height)); color: "black" }
                GradientStop { position: Math.max(0.5, Math.min(0.99, (sg.edge + sg.fullRows * sg.cellH) / Math.max(1, view.height))); color: "black" }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 1 - M.clamp((sg.maxScrollY() - grid.contentY) / (sg.cellH * 0.25))) }
            }
        }
        GridView {
            id: grid
            x: sg.edge + sg.start
            y: sg.edge
            width: sg.cols * sg.cellW + 1           // (+1: GridView floors its own columns: 7 x w / w = 6.9999 on the 1440p)
            height: parent.height - y
            cellWidth: sg.cellW
            cellHeight: sg.cellH
            bottomMargin: Math.max(0, height - sg.fullRows * sg.cellH)
            model: sg.list.length
            reuseItems: true
            cacheBuffer: Math.round(sg.cellH * 2)
            boundsBehavior: Flickable.StopAtBounds
            onContentYChanged: {
                if (gridHover.hovered) sg.hoverIdx = sg.tileAtGrid(gridHover.point.position.x, gridHover.point.position.y, true)
                if (sg.clampingScroll) return
                if (sg.host.focused === region) sg.host.followScroll(region)
            }
            onMovementStarted: {
                sg.scrollMode = "drag"
                sg.syncingScroll = true
                scrollS.to = grid.contentY
                scrollS.jump(grid.contentY)
                sg.syncingScroll = false
                sg.host.quiet(350)
            }
            onMovementEnded: {
                if (sg.scrollMode === "drag") sg.scrollMode = "idle"
                if (sg.host.focused === region) region.syncVisibleFocus()
            }
            delegate: Item {
                id: tile
                required property int index
                readonly property var it: sg.list[index] || null
                readonly property int row: sg.rowOf(index)
                readonly property alias card: face
                readonly property bool on: sg.index === index && region.focused
                readonly property bool under: sg.hoverIdx === index
                width: grid.cellWidth; height: grid.cellHeight
                z: on ? 2 : 0
                readonly property real came: sg.arrival >= 1 ? 1 : M.enter(M.clamp(sg.arrival * 1.6 - 0.15 * Math.max(0, Math.min(4, row - Math.round(grid.contentY / sg.cellH)))))
                opacity: came
                Item {
                    id: face
                    readonly property var it: tile.it
                    readonly property var roles: it ? it.roles : null       // (the launcher's menu reads what can be done with it off it)
                    x: (sg.cols - sg.inRow(tile.row)) * sg.cellW / 2
                    y: (1 - tile.came) * sg.d(26)
                    width: sg.tileW; height: sg.tileH
                    scale: !tile.on ? 1 : press.pressed ? 1.01 : sg.grown
                    Behavior on scale { NumberAnimation { duration: Tokens.ms(press.pressed ? 90 : 260); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn } }
                    RoundImage {
                        anchors.fill: parent
                        radius: sg.d(14)
                        mask: tileMask
                        fill: C.alpha(sg.lk.surfaceHigh, 0.5)
                        shadowBlur: sg.d(14)
                        sourceWidth: sg.pixels
                        source: tile.it ? sg.urlOf(sg.thumbOf(tile.it)) : ""
                    }
                    Rectangle { anchors.fill: parent; radius: sg.d(14); color: "transparent"; border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.09) }
                    Loader {
                        readonly property var it: tile.it
                        anchors.fill: parent
                        active: !!sg.plain && !!tile.it && !sg.thumbOf(tile.it)
                        sourceComponent: sg.plain
                    }
                    // click-only MouseArea inside contentItem so GridView's native click-and-drag scrolling still steals drags
                    // (hover is handled strictly by inputLayer in viewport coords so cached off-screen rows never steal hover)
                    MouseArea {
                        id: press
                        anchors.fill: parent
                        hoverEnabled: false
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: m => {
                            const p = mapToItem(grid, m.x, m.y)
                            if (p.y < 0 || p.y >= grid.height || !tile.it) return
                            const whole = sg.isTileSafe(tile.index)
                            sg.host.pointedTile(region, tile.index, true)       // (a row that only peeks in comes up first)
                            if (m.button !== Qt.LeftButton) sg.menu(tile.it, face)
                            else if (whole) sg.activated(tile.it)
                        }
                    }
                    Loader {                    // (kept while it fades out)
                        readonly property var it: tile.it
                        readonly property Item card: face
                        anchors.fill: parent
                        active: !!sg.does && (tile.under || opacity > 0.01)
                        opacity: tile.under ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Tokens.ms(160) } }
                        sourceComponent: sg.does
                    }
                }
            }
        }
        Spring {
            id: scrollS
            stiffness: 22
            epsilon: 0.25
            onValueChanged: {
                if (sg.syncingScroll) return
                const clamped = Math.max(0, Math.min(sg.maxScrollY(), value))
                sg.syncingScroll = true
                grid.contentY = clamped
                sg.syncingScroll = false
                if (sg.scrollMode === "wheel" && Math.abs(to - value) < sg.tileH * 0.35 && sg.host.focused === region) {
                    region.syncVisibleFocus()
                }
            }
            onMovingChanged: {
                if (!moving) {
                    const wasWheel = sg.scrollMode === "wheel"
                    if (sg.scrollMode !== "drag") sg.scrollMode = "idle"
                    if (wasWheel && sg.host.focused === region) region.syncVisibleFocus()
                }
            }
        }
    }
    // hover and wheel in viewport coordinates (outside GridView so Flickable never reparents handlers into
    // contentItem, never hits off-screen cacheBuffer delegates, and never blocks native click-and-drag on GridView)
    Item {
        id: inputLayer
        x: 0
        y: grid.y
        width: sg.width
        height: grid.height
        HoverHandler {
            id: gridHover
            cursorShape: sg.hoverIdx >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
            onPointChanged: {
                sg.host.notePointer(point.scenePosition)
                const i = sg.tileAtGrid(point.position.x, point.position.y, true)
                sg.hoverIdx = i
                if (i >= 0) sg.host.pointedTile(region, i)
            }
            onHoveredChanged: if (!hovered) sg.hoverIdx = -1
        }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: ev => {
                const isPad = ev.device && ev.device.type === PointerDevice.TouchPad && Math.abs(ev.angleDelta.y) < 120
                const dy = (isPad && ev.pixelDelta.y) ? ev.pixelDelta.y * 1.4
                         : (ev.angleDelta.y ? ev.angleDelta.y / 120 * sg.cellH : ev.pixelDelta.y)
                sg.wheel(dy)
                ev.accepted = true
            }
        }
    }

    // the grid as one place for the focus
    Focusable {
        id: region
        host: sg.host
        anchors.fill: view
        region: true
        mouse: false
        at: sg.index
        fkey: sg.fkey
        lensRadius: sg.d(14)
        readonly property var w: sg.list[sg.index] || null
        tag: w ? sg.tagOf(w) : ""
        act: sg.act
        onActivated: if (w) sg.activated(w)
        function current() { return w }
        function pick(i, revealIfClipped) {
            if (i < 0 || i >= sg.list.length) return
            if (revealIfClipped && !sg.isTileSafe(i)) reveal(i, true)
            if (i !== sg.index) sg.moved(i)
        }
        function rowOf(i) { return sg.rowOf(i) }
        // keep the tile in sight, moving as little as can be, whole rows (the one under them peeks in); same spring as the lens's,
        // so rapid repeats keep full velocity and never fall off-screen
        function reveal(i, animate) {
            if (!sg.list.length || grid.height <= 0) return
            const r = rowOf(i), top = r * sg.cellH, h = sg.fullRows * sg.cellH, maxY = sg.maxScrollY()
            let t = scrollS.moving ? scrollS.to : Math.round(grid.contentY / sg.cellH) * sg.cellH
            t = Math.max(0, Math.min(maxY, Math.max(top - h + sg.cellH, Math.min(top, t))))
            if (!animate) {
                sg.scrollMode = "idle"
                sg.syncingScroll = true
                sg.clampingScroll = true
                scrollS.to = t
                scrollS.jump(t)
                grid.contentY = t
                sg.clampingScroll = false
                sg.syncingScroll = false
                return
            }
            sg.scrollMode = "reveal"
            if (!scrollS.moving && Math.abs(scrollS.value - grid.contentY) > 0.5) {
                sg.syncingScroll = true
                scrollS.jump(grid.contentY)
                sg.syncingScroll = false
            }
            // under sustained fast key/pad repeat, never let scroll lag more than ~1 row behind the focused tile
            let cur = scrollS.value
            if (top + sg.tileH > cur + h + sg.cellH * 0.85) cur = Math.min(maxY, top + sg.cellH - h)
            else if (top < cur - sg.cellH * 0.85) cur = Math.max(0, top)
            if (Math.abs(cur - scrollS.value) > 0.5) {
                sg.syncingScroll = true
                sg.clampingScroll = true
                scrollS.value = cur
                grid.contentY = cur
                sg.clampingScroll = false
                sg.syncingScroll = false
            }
            scrollS.to = t
            if (!scrollS.moving) sg.scrollMode = "idle"
        }
        function nearestVisibleIndex(fromIdx) {
            const first = Math.round(grid.contentY / sg.cellH), last = Math.min(sg.rows, first + sg.fullRows) - 1
            return sg.nearest(Math.max(first, Math.min(last, rowOf(fromIdx))), sg.tileX(fromIdx) + sg.tileW / 2)
        }
        // once wheel or drag scrolling settles, never leave focus on an invisible off-screen tile
        function syncVisibleFocus() {
            if (!sg.list.length || grid.height <= 0) return
            const under = gridHover.hovered ? sg.tileAtGrid(gridHover.point.position.x, gridHover.point.position.y, true) : -1
            if (under >= 0) {
                if (under !== sg.index) sg.moved(under)
                return
            }
            if (sg.isTileSafe(sg.index)) return
            const ni = nearestVisibleIndex(sg.index)
            if (ni !== sg.index) sg.moved(ni)
        }
        function setIndex(i, animate) {
            if (!sg.list.length) return
            i = Math.max(0, Math.min(sg.list.length - 1, i))
            reveal(i, animate)
            sg.moved(i)
        }
        function step(dx, dy) {
            const n = sg.list.length, c = sg.cols
            if (!n) return false
            if (!sg.isTileSafe(sg.index) && sg.scrollMode !== "reveal") {
                const vis = nearestVisibleIndex(sg.index)
                if (vis !== sg.index) { setIndex(vis, true); return true }
            }
            const i = sg.index, row = rowOf(i)
            if (dx) {
                const col = i % c + dx
                if (col < 0 || col >= sg.inRow(row)) return false
                setIndex(i + dx, true); return true
            }
            if (row + dy < 0 || row + dy >= sg.rows) return false
            setIndex(sg.nearest(row + dy, sg.tileX(i) + sg.tileW / 2), true); return true
        }
        // coming in from elsewhere: from above, the tile under where the focus was in the first row in sight;
        // otherwise where it was
        function enterFrom(r, dx, dy) {
            if (dy > 0 && sg.list.length)
                setIndex(sg.nearest(Math.min(sg.rows - 1, Math.round(grid.contentY / sg.cellH)), sg.mapFromItem(sg.host, r.x + r.width / 2, 0).x), true)
            else reveal(sg.index, true)
        }
        function lensClipRect() {
            // (only where tiles go out of sight: a shelf that's all there has room for the ring's glow)
            const up = grid.contentY > 1 ? 0 : sg.d(40), down = sg.maxScrollY() - grid.contentY > 1 ? 0 : sg.d(40)
            return view.mapToItem(sg.host, 0, -up, view.width, view.height + up + down)
        }
        function lensRect() {
            if (!sg.list.length) return null
            const i = sg.index, more = (sg.grown - 1) / 2, x = sg.tileX(i) - sg.tileW * more, y = rowOf(i) * sg.cellH - grid.contentY - sg.tileH * more
            return inputLayer.mapToItem(sg.host, x, y, sg.tileW * sg.grown, sg.tileH * sg.grown)
        }
        Component.onCompleted: revealSoon.restart()
    }
    // the list arrives after the page (or a new one replaces it): the grid goes to the focused one
    Timer { id: revealSoon; interval: 0; onTriggered: { region.reveal(sg.index, false); if (sg.host.focused === region) sg.host.relens(true) } }
    onPlanChanged: revealSoon.restart()
    onIndexChanged: sg.host.tileMoved(region)
    property int lastCount: 0
    onListChanged: if (list.length !== lastCount) { lastCount = list.length; revealSoon.restart() }
    function toTop() {
        sg.scrollMode = "idle"
        sg.syncingScroll = true
        sg.clampingScroll = true
        scrollS.to = 0
        scrollS.jump(0)
        grid.contentY = 0
        sg.clampingScroll = false
        sg.syncingScroll = false
        revealSoon.restart()
    }
    function wheel(dy) {
        const maxY = sg.maxScrollY()
        if (maxY <= 0) return
        const base = scrollS.moving ? scrollS.to : grid.contentY
        const target = Math.max(0, Math.min(maxY, base - dy))
        sg.scrollMode = "wheel"
        if (!scrollS.moving && Math.abs(scrollS.value - grid.contentY) > 0.5) {
            sg.syncingScroll = true
            scrollS.jump(grid.contentY)
            sg.syncingScroll = false
        }
        scrollS.to = target
        if (!scrollS.moving) sg.scrollMode = "idle"
        sg.host.quiet(320)
    }
}
