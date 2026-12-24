pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import org.kde.kirigami as Kirigami
import Rice
import Atom
import AtomBar
import "../model.js" as L

// The workbench: the real bar, and what the taskbar editor draws over and beside it. The caption (whose taskbar,
// its islands, style, material) with Undo / Redo / Done, the zones' names, a tag over each island (its name; drag
// it to move the island), rings for the focus, the pointer and the selection, an empty centre's slot, and the widget
// or island being dragged. One MouseArea takes the pointer over the bar and its tags: press and drag moves a widget
// (or an island, by its tag), a click selects. On the bar's own edges it's the bar that is dragged: its size, its length.
Item {
    id: bench
    required property var host                  // the EditorWindow
    readonly property var w: bench.host
    readonly property var b: bench.w.bar
    anchors.fill: parent
    readonly property real shown: bench.w.enter(120, 520)

    // the islands the bar shows, in order (a plain list: the tags are drawn from it, nothing holds a press in them)
    readonly property var islandIds: {
        const b = bench.b
        if (!b)
            return []
        void b.model
        void b.geo
        return bench.w.shownIslands()
    }
    readonly property int tags: bench.islandIds.length
    readonly property bool horiz: bench.w.horizontal
    // the inner edge of the bar (toward the room), and which way the room is
    readonly property real inner: bench.w.atBottom ? bench.w.barRect.y : bench.w.atTop ? bench.w.barRect.y + bench.w.barRect.height
                                : bench.w.atLeft ? bench.w.barRect.x + bench.w.barRect.width : bench.w.barRect.x
    readonly property real outward: bench.w.atBottom || bench.w.atRight ? -1 : 1     // from the bar into the room

    // ---- the caption ----
    readonly property var disp: bench.w.pal.values._display || ({})
    readonly property string screenLabel: bench.disp.label || bench.w.screenName
    readonly property var styleInfo: (Editor.catalog.styles || []).find(s => bench.b && s.id === bench.b.styleId) ?? null
    readonly property string materialName: {
        const id = Prefs.material(bench.w.pal, "taskbar")
        const m = (Editor.catalog.materials || []).find(x => x.id === id)
        return m ? m.name : id
    }
    Item {
        id: caption
        opacity: bench.shown
        x: bench.horiz ? bench.w.d(60) : bench.w.box.x + bench.w.sideM
        y: bench.w.atBottom ? bench.inner - bench.w.d(150) : bench.w.atTop ? bench.inner + bench.w.d(110)
                            : bench.w.box.y + bench.w.box.height - bench.w.d(40)
        width: bench.horiz ? bench.w.width - 2 * bench.w.d(60) : bench.w.box.width - 2 * bench.w.sideM
        height: bench.w.d(40)
        Rectangle {
            x: -bench.w.d(18)
            anchors.verticalCenter: parent.verticalCenter
            width: words.width + bench.w.d(40)
            height: bench.w.d(50)
            radius: height / 2
            color: bench.w.plate
        }
        Item {
            id: words
            width: sub.x + sub.implicitWidth
            height: parent.height
            Text {
                id: whose
                anchors.verticalCenter: parent.verticalCenter
                text: "The " + bench.screenLabel + "'s taskbar"
                font.family: bench.w.wide
                font.pixelSize: bench.w.d(30)
                font.weight: 650
                font.variableAxes: ({ "wdth": 112, "wght": 650 })
                color: bench.w.ink
            }
            Text {
                id: sub
                x: whose.implicitWidth + bench.w.d(16)
                anchors.baseline: whose.baseline
                text: bench.tags + (bench.tags === 1 ? " island" : " islands") + " · " + (bench.styleInfo ? bench.styleInfo.name : (bench.b ? bench.b.styleId : ""))
                      + " style · " + bench.materialName
                font.family: bench.w.sans
                font.pixelSize: bench.w.d(15)
                color: bench.w.ink
            }
        }
        // Undo, Redo, Done
        Row {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: bench.w.d(8)
            Repeater {
                model: [{ key: "undo", label: "Undo", icon: "edit-undo" }, { key: "redo", label: "Redo", icon: "edit-redo" },
                        { key: "done", label: "Done", icon: "dialog-ok" }]
                delegate: Rectangle {
                    id: btn
                    required property var modelData
                    readonly property bool off: (btn.modelData.key === "undo" && !Editor.canUndo) || (btn.modelData.key === "redo" && !Editor.canRedo)
                    readonly property bool main: btn.modelData.key === "done"
                    Accessible.role: Accessible.Button
                    Accessible.name: btn.modelData.label
                    Accessible.onPressAction: if (!btn.off) btn.go()
                    function go() {
                        if (btn.modelData.key === "done") Editor.done()
                        else bench.w.undoRedo(btn.modelData.key === "redo")
                    }
                    width: btnRow.implicitWidth + bench.w.d(30)
                    height: bench.w.d(40)
                    radius: height / 2
                    color: btn.main ? (btnArea.containsMouse ? C.mix(bench.w.primary, "#ffffff", 0.12) : bench.w.primary)
                                    : btnArea.containsMouse && !btn.off ? C.mix(bench.w.plate, bench.w.ink, 0.16) : bench.w.plate
                    border.width: btn.main ? 0 : 1
                    border.color: bench.w.rim
                    Row {
                        id: btnRow
                        anchors.centerIn: parent
                        opacity: btn.off ? 0.62 : 1
                        spacing: bench.w.d(8)
                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: bench.w.d(18)
                            height: width
                            source: btn.modelData.icon
                            isMask: true
                            color: btn.main ? bench.w.pal.primaryInk : bench.w.ink
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: btn.modelData.label
                            font.family: bench.w.sans
                            font.pixelSize: bench.w.d(14.5)
                            font.weight: Font.DemiBold
                            color: btn.main ? bench.w.pal.primaryInk : bench.w.ink
                        }
                    }
                    MouseArea {
                        id: btnArea
                        anchors.fill: parent
                        hoverEnabled: true
                        enabled: !btn.off
                        cursorShape: Qt.PointingHandCursor
                        onClicked: btn.go()
                    }
                }
            }
        }
    }

    // ---- the zones' names (a horizontal bar) ----
    Repeater {
        model: bench.horiz ? [["Start", 0], ["Centre", 0.5], ["End", 1]] : []
        delegate: Rectangle {
            id: zoneName
            required property var modelData
            opacity: bench.w.sizing ? 0 : bench.shown          // (the drag's own label is there)
            readonly property real edge: bench.w.d(8)           // (the tags' own margin)
            x: bench.w.barRect.x + zoneName.edge + (bench.w.barRect.width - 2 * zoneName.edge - width) * zoneName.modelData[1]
            y: bench.w.atBottom ? bench.inner - bench.w.d(88) : bench.inner + bench.w.d(64)
            width: zoneText.implicitWidth + bench.w.d(20)
            height: bench.w.d(24)
            radius: height / 2
            color: bench.w.plate
            Text {
                id: zoneText
                anchors.centerIn: parent
                text: zoneName.modelData[0].toUpperCase()
                font.family: bench.w.sans
                font.pixelSize: Math.max(8, bench.w.d(11.5))
                font.weight: Font.DemiBold
                font.letterSpacing: bench.w.d(1.6)
                color: bench.w.ink
            }
        }
    }

    // ---- the islands' tags ----
    readonly property real tagH: bench.w.d(28)
    // every tag's rect: centred over its island, then pushed apart where narrow islands sit close (one pass each way)
    readonly property var tagLayout: {
        const b = bench.b, out = {}
        if (!b)
            return out
        void b.live
        void b.islandInfo
        const gap = bench.w.d(6), m = bench.w.d(8)
        const list = []
        for (const id of bench.islandIds) {
            const r = bench.w.islandRect(id)
            if (!r)
                continue
            const name = bench.w.islandName(id)
            const tw = Math.max(bench.w.d(44), name.length * bench.w.d(7.6) + bench.w.d(22))
            if (bench.horiz)
                list.push({ id: id, at: r.x + r.width / 2 - tw / 2, len: tw })
            else
                list.push({ id: id, at: r.y + r.height / 2 - bench.tagH / 2, len: bench.tagH, tw: tw })
        }
        list.sort((p, q) => p.at - q.at)
        const span = bench.horiz ? bench.w.width : bench.w.height
        for (let i = 0; i < list.length; i++)
            list[i].at = Math.max(i ? list[i - 1].at + list[i - 1].len + gap : m, list[i].at)
        for (let i = list.length - 1; i >= 0; i--)
            list[i].at = Math.min(i < list.length - 1 ? list[i + 1].at - gap - list[i].len : span - m - list[i].len, list[i].at)
        for (const t of list) {
            if (bench.horiz) {
                const y = bench.w.atBottom ? bench.inner - bench.w.d(14) - bench.tagH : bench.inner + bench.w.d(14)
                out[t.id] = Qt.rect(t.at, y, t.len, bench.tagH)
            } else {
                const x = bench.w.atLeft ? bench.inner + bench.w.d(12) : bench.inner - bench.w.d(12) - t.tw
                out[t.id] = Qt.rect(x, t.at, t.tw, bench.tagH)
            }
        }
        return out
    }
    function tagRect(id) { return bench.tagLayout[id] || null }
    Repeater {
        model: bench.islandIds
        delegate: Rectangle {
            id: tag
            required property string modelData
            readonly property rect rr: bench.tagLayout[tag.modelData] || Qt.rect(0, 0, 0, 0)
            readonly property bool focused: bench.w.zone === "bench" && bench.w.level === "island" && bench.w.focusIsland === tag.modelData
            readonly property bool picked: !!bench.w.selected && bench.w.selected.kind === "island" && bench.w.selected.id === tag.modelData
            readonly property bool hovered: bench.w.hoverIsland === tag.modelData
            readonly property bool moving: !!bench.w.held && bench.w.held.kind === "island" && bench.w.held.id === tag.modelData
            Accessible.role: Accessible.Button
            Accessible.name: bench.w.islandName(tag.modelData)
            Accessible.description: "Island"
            Accessible.onPressAction: bench.w.select("island", tag.modelData)
            opacity: bench.shown
            x: tag.rr.x
            y: tag.rr.y
            width: tag.rr.width
            height: tag.rr.height
            radius: height / 2
            color: tag.picked || tag.moving ? bench.w.primary : tag.hovered || tag.focused ? C.alpha(bench.w.pal.surfaceLowest, 0.82)
                                                                                         : bench.w.plate
            border.width: tag.focused ? bench.w.d(2) : 1
            border.color: tag.focused ? bench.w.lens : bench.w.rim
            Text {
                anchors.centerIn: parent
                text: bench.w.islandName(tag.modelData)
                font.family: bench.w.sans
                font.pixelSize: Math.max(9, bench.w.d(12.5))
                font.weight: Font.DemiBold
                color: tag.picked || tag.moving ? bench.w.pal.primaryInk : bench.w.ink
            }
        }
    }

    // ---- an empty centre: a slot to bring a widget into ----
    readonly property bool centreEmpty: !!bench.b && bench.horiz && bench.b.model.zones.center.length === 0
    Item {
        id: slot
        visible: bench.centreEmpty
        Accessible.role: Accessible.Button
        Accessible.name: "Add a widget in the centre"
        Accessible.onPressAction: slot.fill()
        function fill() {
            bench.w.addTarget = { zone: "center", kind: "new", index: 0 }
            bench.w.zone = "widgets"
        }
        opacity: bench.shown * (slotArea.containsMouse || (bench.w.addTarget && bench.w.addTarget.zone === "center") ? 1 : 0.7)
        width: bench.w.d(74)
        height: bench.b ? Math.max(bench.w.d(24), bench.b.crossLength - bench.w.d(4)) : 0
        x: bench.w.barRect.x + bench.w.barRect.width / 2 - width / 2
        y: bench.b ? bench.w.barRect.y + bench.b.crossStart + bench.w.d(2) : 0
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: C.alpha(bench.w.ink, 0.55)
                strokeWidth: Math.max(1, bench.w.d(1.5))
                strokeStyle: ShapePath.DashLine
                dashPattern: [4, 3]
                fillColor: C.alpha(bench.w.ink, 0.06)
                PathRectangle { x: 0; y: 0; width: slot.width; height: slot.height; radius: bench.w.d(12) }
            }
        }
        Text {
            anchors.centerIn: parent
            text: "+"
            font.family: bench.w.sans
            font.pixelSize: bench.w.d(24)
            color: bench.w.ink
        }
        MouseArea {
            id: slotArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: slot.fill()
        }
    }

    // ---- rings ----
    component Ring: Rectangle {
        id: ring
        property rect at: Qt.rect(0, 0, 0, 0)
        property real grow: bench.w.d(3)
        x: ring.at.x - ring.grow
        y: ring.at.y - ring.grow
        width: ring.at.width + 2 * ring.grow
        height: ring.at.height + 2 * ring.grow
        radius: bench.w.d(11)
        color: "transparent"
        border.width: bench.w.d(2)
        border.color: bench.w.lens
        visible: ring.at.width > 0
    }
    function ringFor(kind, id) {
        void bench.b.live
        void bench.b.islandInfo
        const r = kind === "island" ? bench.w.islandRect(id) : bench.w.itemRect(Number(id))
        return r || Qt.rect(0, 0, 0, 0)
    }
    // the pointer's widget (faint)
    Ring {
        at: bench.w.hoverItem && !bench.w.held && bench.w.input === "pointer" ? bench.ringFor("item", bench.w.hoverItem) : Qt.rect(0, 0, 0, 0)
        border.color: C.alpha(bench.w.lens, 0.45)
        opacity: bench.shown
    }
    // the selection
    Ring {
        at: bench.w.selected && !bench.w.held ? bench.ringFor(bench.w.selected.kind, bench.w.selected.id) : Qt.rect(0, 0, 0, 0)
        border.color: bench.w.primary
        grow: bench.w.d(5)
        opacity: bench.shown
    }
    // the keys' focus (soft glow under the ring)
    readonly property rect focusAt: bench.w.zone !== "bench" || bench.w.input === "pointer" || !bench.b ? Qt.rect(0, 0, 0, 0)
        : bench.w.held ? bench.ringFor(bench.w.held.kind, bench.w.held.id)
        : bench.w.level === "island" ? bench.ringFor("island", bench.w.focusIsland) : bench.ringFor("item", bench.w.focusItem)
    RectangularShadow {
        visible: bench.focusAt.width > 0
        x: bench.focusAt.x - bench.w.d(3)
        y: bench.focusAt.y - bench.w.d(3)
        width: bench.focusAt.width + bench.w.d(6)
        height: bench.focusAt.height + bench.w.d(6)
        radius: bench.w.d(11)
        blur: bench.w.d(18)
        color: C.alpha(bench.w.primary, 0.45)
    }
    Ring { at: bench.focusAt; opacity: bench.shown }

    // ---- the bar's own edges: a grip on each one that can be dragged, and the bar it'll be while one is ----
    readonly property string edge: bench.w.sizing ? bench.w.sizing.which : bench.w.hoverEdge
    component Grip: Item {
        id: grip
        required property string which
        readonly property bool side: grip.which !== "inner"          // (on an end of the bar)
        readonly property bool on: bench.edge === grip.which
        readonly property bool upright: grip.side === bench.horiz    // (a tall one)
        readonly property rect at: bench.w.sizing ? bench.w.sizing.rect : bench.w.barRect
        readonly property bool full: grip.side && !bench.w.sizing && (bench.horiz ? grip.at.width >= bench.w.width - 1 : grip.at.height >= bench.w.height - 1)
        readonly property real thick: Math.max(3, bench.w.d(4))
        readonly property real cx: !bench.horiz && !grip.side ? bench.innerOf(grip.at) + bench.outward * bench.w.d(3)
                                 : bench.horiz && grip.side ? (grip.which === "start" ? grip.at.x + bench.w.d(3) : grip.at.x + grip.at.width - bench.w.d(3))
                                 : grip.at.x + grip.at.width / 2
        readonly property real cy: bench.horiz && !grip.side ? bench.innerOf(grip.at) + bench.outward * bench.w.d(3)
                                 : !bench.horiz && grip.side ? (grip.which === "start" ? grip.at.y + bench.w.d(3) : grip.at.y + grip.at.height - bench.w.d(3))
                                 : grip.at.y + grip.at.height / 2
        // (an end in the screen's corner sits on the first island: only when it's pointed at)
        opacity: bench.shown * (grip.on ? 1 : bench.w.held || grip.full || bench.w.sizing ? 0 : 0.45)
        Behavior on opacity { NumberAnimation { duration: Tokens.ms(140) } }
        // the edge, lit
        Rectangle {
            visible: grip.on
            readonly property real t: Math.max(2, bench.w.d(2))
            x: grip.upright ? (grip.side ? (grip.which === "start" ? grip.at.x : grip.at.x + grip.at.width - width) : bench.innerOf(grip.at) - width / 2) : grip.at.x
            y: grip.upright ? grip.at.y : (grip.side ? (grip.which === "start" ? grip.at.y : grip.at.y + grip.at.height - height) : bench.innerOf(grip.at) - height / 2)
            width: grip.upright ? t : grip.at.width
            height: grip.upright ? grip.at.height : t
            radius: t / 2
            color: C.alpha(bench.w.primary, 0.75)
        }
        Rectangle {
            readonly property real len: grip.on ? bench.w.d(64) : bench.w.d(44)
            width: grip.upright ? grip.thick : grip.side ? Math.min(len, bench.w.barRect.width * 0.6) : len
            height: grip.upright ? (grip.side ? Math.min(len, bench.w.barRect.height * 0.6) : len) : grip.thick
            x: Math.round(grip.cx - width / 2)
            y: Math.round(grip.cy - height / 2)
            radius: grip.thick / 2
            color: grip.on ? bench.w.primary : bench.w.ink
        }
    }
    function innerOf(r) {
        return bench.w.atBottom ? r.y : bench.w.atTop ? r.y + r.height : bench.w.atLeft ? r.x + r.width : r.x
    }
    Rectangle {
        visible: !!bench.w.sizing
        readonly property rect at: bench.w.sizing ? bench.w.sizing.rect : Qt.rect(0, 0, 0, 0)
        x: at.x
        y: at.y
        width: at.width
        height: at.height
        color: C.alpha(bench.w.primary, 0.16)
        border.width: 1
        border.color: C.alpha(bench.w.primary, 0.55)
    }
    Grip { which: "inner"; visible: bench.w.canSize }
    Grip { which: "start"; visible: bench.w.canLength }
    Grip { which: "end"; visible: bench.w.canLength }
    Rectangle {
        id: sizeTag
        visible: !!bench.w.sizing
        readonly property rect at: bench.w.sizing ? bench.w.sizing.rect : Qt.rect(0, 0, 0, 0)
        readonly property real mid: bench.edge === "start" ? 0 : bench.edge === "end" ? 1 : 0.5
        width: sizeText.implicitWidth + bench.w.d(28)
        height: bench.w.d(34)
        radius: height / 2
        color: bench.w.primary
        x: bench.horiz ? Math.max(bench.w.d(12), Math.min(bench.w.width - width - bench.w.d(12), at.x + at.width * mid - width / 2))
                       : bench.innerOf(at) + (bench.outward > 0 ? bench.w.d(52) : -bench.w.d(52) - width)
        y: bench.horiz ? bench.innerOf(at) + (bench.outward > 0 ? bench.w.d(52) : -bench.w.d(52) - height)
                       : Math.max(bench.w.d(12), Math.min(bench.w.height - height - bench.w.d(12), at.y + at.height * mid - height / 2))
        Text {
            id: sizeText
            anchors.centerIn: parent
            text: bench.w.sizing ? bench.w.sizing.label : ""
            font.family: bench.w.sans
            font.pixelSize: bench.w.d(15)
            font.weight: Font.DemiBold
            color: bench.w.pal.primaryInk
        }
    }

    // ---- the pointer over the bar and the tags ----
    property point pressAt: Qt.point(0, 0)
    property var pressOn: null                  // {kind, id}
    property bool dragged: false
    MouseArea {
        id: area
        readonly property real band: bench.tagH + bench.w.d(22)
        x: bench.horiz ? 0 : (bench.w.atLeft ? 0 : bench.inner - band)
        y: bench.horiz ? (bench.w.atBottom ? bench.inner - band : 0) : 0
        width: bench.horiz ? bench.w.width : (bench.w.atLeft ? bench.inner + band : bench.w.width - bench.inner + band)
        height: bench.horiz ? (bench.w.atBottom ? bench.w.height - bench.inner + band : bench.inner + band) : bench.w.height
        hoverEnabled: true
        preventStealing: true
        cursorShape: bench.edge === "" ? Qt.ArrowCursor : (bench.edge === "inner") === bench.horiz ? Qt.SizeVerCursor : Qt.SizeHorCursor
        function hit(p) {
            const e = bench.w.edgeAt(p)
            if (e)
                return { kind: "edge", id: e }
            for (const id of bench.islandIds) {
                const t = bench.tagRect(id)
                if (t && p.x >= t.x && p.x < t.x + t.width && p.y >= t.y && p.y < t.y + t.height)
                    return { kind: "island", id: id }
            }
            const a = bench.w.itemAt(p)
            return a ? { kind: "item", id: a } : null
        }
        onPositionChanged: mouse => {
            const p = area.mapToItem(bench, mouse.x, mouse.y)
            if (!area.pressed) {
                const h = area.hit(p)
                bench.w.hoverItem = h && h.kind === "item" ? h.id : 0
                bench.w.hoverIsland = h && h.kind === "island" ? h.id : ""
                bench.w.hoverEdge = h && h.kind === "edge" ? h.id : ""
                return
            }
            if (bench.pressOn && bench.pressOn.kind === "edge") {
                if (bench.w.sizing)
                    bench.w.sizeTo(p)
                return
            }
            if (!bench.dragged && bench.pressOn && Math.hypot(p.x - bench.pressAt.x, p.y - bench.pressAt.y) > bench.w.d(8)) {
                bench.dragged = bench.w.grab(bench.pressOn.kind, bench.pressOn.id, true)
                bench.w.hoverItem = 0
            }
            if (bench.dragged)
                bench.w.dragTo(p)
        }
        onPressed: mouse => {
            const p = area.mapToItem(bench, mouse.x, mouse.y)
            bench.pressAt = p
            bench.pressOn = area.hit(p)
            bench.dragged = false
            bench.w.zone = "bench"
            if (bench.pressOn && bench.pressOn.kind === "edge")
                bench.w.sizeGrab(bench.pressOn.id, p)
        }
        onReleased: mouse => {
            if (bench.dragged) {
                bench.w.drop()
            } else if (bench.pressOn && bench.pressOn.kind === "edge") {
                bench.w.sizeDrop()
                bench.w.hoverEdge = ""
            } else if (bench.pressOn) {
                bench.w.select(bench.pressOn.kind, bench.pressOn.id)
            } else {
                bench.w.selected = null
            }
            bench.dragged = false
            bench.pressOn = null
        }
        onCanceled: {
            if (bench.dragged)
                bench.w.cancel()
            bench.dragged = false
            bench.w.sizing = null
        }
        onExited: { bench.w.hoverItem = 0; bench.w.hoverIsland = ""; bench.w.hoverEdge = "" }
    }

    // ---- what's being dragged ----
    Item {
        id: ghost
        readonly property var h: bench.w.held
        readonly property bool on: (!!ghost.h && ghost.h.pointer) || !!bench.w.dragging
        readonly property bool island: !!ghost.h && ghost.h.kind === "island"
        readonly property bool leaving: !!ghost.h && ghost.h.away
        readonly property var ap: ghost.h && !ghost.island ? bench.w.appletOf(ghost.h.id) : null
        visible: ghost.on
        x: bench.w.ghostAt.x - width / 2
        y: bench.w.ghostAt.y - height / 2
        width: ghost.island ? islandName.implicitWidth + bench.w.d(36) : bench.w.d(66)
        height: ghost.island ? bench.w.d(44) : bench.w.d(66)
        scale: 1.06
        RectangularShadow {
            anchors.fill: parent
            radius: card.radius
            blur: bench.w.d(30)
            offset: Qt.vector2d(0, bench.w.d(12))
            color: C.alpha("#000000", 0.35)
        }
        Rectangle {
            id: card
            anchors.fill: parent
            radius: ghost.island ? height / 2 : bench.w.d(18)
            color: ghost.leaving ? C.alpha(bench.w.danger, 0.85) : C.alpha(bench.w.pal.surfaceLowest, 0.9)
            border.width: bench.w.d(2)
            border.color: ghost.leaving ? bench.w.danger : bench.w.lens
            Kirigami.Icon {
                anchors.centerIn: parent
                visible: !ghost.island && !(bench.w.dragging && bench.w.dragging.symbol)
                width: bench.w.d(38)
                height: width
                source: ghost.ap ? String(ghost.ap.icon || "plasma") : bench.w.dragging ? (bench.w.dragging.icon || "plasma") : "plasma"
            }
            Text {
                anchors.centerIn: parent
                visible: !ghost.island && !!bench.w.dragging && !!bench.w.dragging.symbol && !ghost.ap
                text: bench.w.dragging ? bench.w.dragging.symbol : ""
                font.family: Tokens.font.icons
                font.pixelSize: bench.w.d(34)
                color: bench.w.ink
            }
            Text {
                id: islandName
                anchors.centerIn: parent
                visible: ghost.island
                text: ghost.island ? bench.w.islandName(ghost.h.id) : ""
                font.family: bench.w.sans
                font.pixelSize: bench.w.d(15)
                font.weight: Font.DemiBold
                color: bench.w.ink
            }
        }
        Text {
            anchors.top: parent.bottom
            anchors.topMargin: bench.w.d(10)
            anchors.horizontalCenter: parent.horizontalCenter
            visible: ghost.leaving
            text: "Remove"
            font.family: bench.w.sans
            font.pixelSize: bench.w.d(14)
            font.weight: Font.DemiBold
            color: bench.w.ink
        }
    }
}
