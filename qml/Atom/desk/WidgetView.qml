import QtQuick
import QtQuick.Effects
import Rice
import Atom

// One widget of the desktop, all of it: the widget itself (a DeskWidget), what's behind it, its shadow, the figures on it, and what's
// near in the wallpaper in front of it. It covers a part of its screen (`origin`: that part's top left there) and says how much it
// needs (`needs`). Who shows it: the desktop's windows (plasmoids/com.viviatech.desk WidgetWindow.qml), and whatever draws a
// picture of a desktop.
//
//   WidgetView { desk: ...; entry: <one of show.py's>; lines: <those that are lines of it>; origin: Qt.point(x, y) }
//
// What's drawn, from the bottom: the shade or the glass, the widget (with its shadow), the figures; and what's near in the picture
// is cut out of all three where it stands in front, so the wallpaper under the window shows through: the same as the near thing
// drawn over it, without a second copy of the wallpaper to line up with Plasma's to the pixel.
Item {
    id: view
    required property var desk              // the desktop it's on (DeskWidget.qml)
    property var entry: null                // atom/desk/show.py: { id, url, options, box, align, ink, back, u, plate, mask, figures, face, line }
    property var lines: []                  // the entries that have only a line of this one's to say something in
    property point origin: Qt.point(0, 0)
    property bool still: false
    property bool awake: true

    readonly property DeskWidget widget: loader.ok ? loader.item : null
    readonly property bool alone: !!entry && entry.line === true               // a line, and there's no clock it could be one of
    readonly property bool shown: !!widget && (alone ? widget.line !== "" : widget.shown)
    readonly property var screen: desk.screen
    readonly property var box: entry && entry.box ? entry.box : ({ x: 0, y: 0, w: 1, h: 1 })
    readonly property string back: entry ? entry.back || "none" : "none"
    readonly property real u: entry ? entry.u || 1 : 1

    // ---- the room it takes on its screen, on whole pixels: { x, y, w, h }, null while there's nothing to show
    readonly property real spread: {            // round its box, for what fades out there
        if (!widget) return 0
        const least = back === "glass" ? 30 : widget.shadow || back === "shade" ? 24 : 4
        return back === "shade" ? Math.max(least, Math.max(36, Math.min(72, box.h * 0.3)) - widget.inset) : least
    }
    readonly property var needs: {
        if (!widget) return null
        const b = widget.bounds, left = box.x + place.pad + b.x, top_ = box.y + place.pad + b.y, m = spread + place.pad
        let x0 = left - m, y0 = top_ - m, x1 = left + b.width + m, y1 = top_ + b.height + m
        for (let i = 0; i < Math.min(standing.length, perches.length); i++) {
            const p = perches[i], cx = box.x + place.pad + p.x + p.width / 2, y = box.y + place.pad + p.y
            x0 = Math.min(x0, cx - 370 * u); x1 = Math.max(x1, cx + 370 * u); y0 = Math.min(y0, y - 104 * u)
        }
        x0 = Math.max(0, Math.floor(x0)); y0 = Math.max(0, Math.floor(y0))
        return { x: x0, y: y0, w: Math.max(1, Math.min(screen.w, Math.ceil(x1)) - x0), h: Math.max(1, Math.min(screen.h, Math.ceil(y1)) - y0) }
    }

    // ---- what takes the pointer, in here; everywhere else a click goes to what's under it
    readonly property var areas: {
        const out = []
        if (!shown) return out
        for (const it of widget.touch) if (it && it.visible) out.push(area(it))
        for (let i = 0; i < figures.count; i++) {
            const o = figures.itemAt(i), one = o ? o.item : null
            for (const it of one && one.touch ? one.touch : []) if (it && it.visible) out.push(area(it))
        }
        return out.filter(r => r.width >= 1 && r.height >= 1)
    }
    // where an item lies in here, for as long as it does (every step of the way up is read, so what's bound to it follows;
    // what it's turned or scaled by isn't)
    function area(it) {
        let x = 0, y = 0, a = 1
        for (let p = it; p && p !== view; p = p.parent) { x += p.x; y += p.y; if (p !== stage) a *= p.opacity }
        return { x: x, y: y, width: it.width, height: it.height, opacity: a }
    }

    HoverHandler { id: hover }

    Item {
        id: stage
        anchors.fill: parent
        // what's near comes with its picture: the rest waits for it
        opacity: !cut.active || cut.item.ready ? 1 : 0
        Behavior on opacity { enabled: !view.still; NumberAnimation { duration: Tokens.slow; easing.type: Tokens.enter } }
        layer.enabled: cut.active
        layer.effect: MultiEffect {
            maskEnabled: true
            maskInverted: true
            maskSource: cutTex
            maskThresholdMin: 0.5               // (with the full spread: the mask's alpha, smoothly)
            maskSpreadAtMin: 1.0
        }

        Loader {
            id: shade
            anchors.fill: parent
            property bool wanted: view.back === "shade" && view.shown
            opacity: wanted ? 1 : 0
            active: opacity > 0.001
            visible: active
            Behavior on opacity { enabled: !view.still; NumberAnimation { duration: Tokens.ms(900); easing.type: Easing.InOutSine } }
            sourceComponent: Haze {
                desk: view.desk
                origin: view.origin
                dark: view.widget ? view.widget.dark : false
                room: view.spread + (view.widget ? view.widget.inset : 0) - 3
                rows: {
                    const w = view.widget
                    if (!w) return []
                    if (view.alone) return [view.area(only)]
                    const some = []
                    for (const it of w.words) if (it) some.push(it)
                    return some.length ? some.filter(it => it.visible && it.width >= 1 && it.height >= 1).map(it => view.area(it)) : [view.area(place)]
                }
            }
        }
        Loader {
            id: glass
            active: view.back === "glass" && view.widget !== null
            readonly property rect r: view.widget ? view.widget.plate : Qt.rect(0, 0, 0, 0)
            readonly property real by: 16 * view.u              // (atom/desk/place.py PLATE)
            property real rx: r.x
            property real ry: r.y
            property real rw: r.width
            property real rh: r.height
            component Eased: Behavior { enabled: !view.still && glass.item !== null; NumberAnimation { duration: Tokens.slow; easing.type: Tokens.enter } }
            Eased on rx {}
            Eased on ry {}
            Eased on rw {}
            Eased on rh {}
            x: place.x + rx - by; y: place.y + ry - by
            width: rw + 2 * by; height: rh + 2 * by
            sourceComponent: Item {
                Item { id: behind; visible: false; width: view.width; height: view.height; Wall { desk: view.desk; origin: view.origin } }
                ShaderEffectSource { id: behindTex; sourceItem: behind; visible: false; width: view.width; height: view.height }
                Frost {
                    anchors.fill: parent
                    backdrop: behindTex
                    originX: glass.x; originY: glass.y
                    radius: Math.min(Tokens.radius.xl * view.u, height / 2)
                    tint: view.desk.pal.surfaceLowest
                    tintAlpha: view.desk.pal.light ? 0.55 : 0.5
                    rimA: view.desk.pal.primary; rimB: view.desk.pal.tertiary
                }
            }
        }

        Item {
            id: place                   // the widget's own: what's in its place, inside the glass
            readonly property real pad: view.entry ? view.entry.plate || 0 : 0
            x: view.box.x + pad - view.origin.x; y: view.box.y + pad - view.origin.y
            width: view.box.w - 2 * pad; height: view.box.h - 2 * pad
            // one soft shadow (a glow, on dark ink) under everything. With clear room round it: a blur that reached the edge smeared into a line
            readonly property bool shaded: !!view.widget && view.widget.shadow && view.back !== "glass"
            layer.enabled: shaded
            layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: view.widget && view.widget.dark ? "#ffffff" : "#000000"
                shadowOpacity: view.widget && view.widget.dark ? 0.5 : 0.55
                shadowBlur: 0.6
                shadowVerticalOffset: view.widget && view.widget.dark ? 0 : 2
                shadowHorizontalOffset: 0
            }
            Loader {
                id: loader
                anchors.fill: parent
                visible: !view.alone
                readonly property bool ok: status === Loader.Ready && item instanceof DeskWidget
                readonly property string file: view.entry ? view.entry.url : ""
                onFileChanged: if (file) setSource(file, view.given(view.entry, view.alone)); else source = ""
                onStatusChanged: if (status === Loader.Error) console.warn("atom desk: this widget doesn't load, so it isn't there:", file)
                onLoaded: {
                    if (!(item instanceof DeskWidget)) return console.warn("atom desk: this widget isn't a DeskWidget, so it isn't there:", file)
                    view.hand(item, () => view.entry)
                    item.brief = Qt.binding(() => view.alone)
                    item.hovered = Qt.binding(() => hover.hovered)
                    item.aside = Qt.binding(() => view.aside)
                }
            }
            Text {
                id: only
                visible: view.alone
                width: Math.min(implicitWidth, parent.width)
                x: view.widget ? (parent.width - width) * view.widget.lean : 0
                anchors.verticalCenter: parent.verticalCenter
                text: view.alone && view.widget ? view.widget.line : ""
                elide: Text.ElideRight
                color: view.widget ? view.widget.ink : "white"
                font { family: Tokens.font.ui; weight: Font.Medium; pixelSize: Math.max(10, Math.round(15 * view.u)) }
            }
        }

        // ---- the figures on it, outside its shadow: each on a perch of its own, in turn, then on shares of them
        Repeater {
            id: figures
            model: view.here
            Loader {
                id: one
                required property string modelData
                readonly property var fig: ((view.entry || {}).figures || []).find(f => f.key === modelData) || null
                readonly property int turn: view.standing.indexOf(modelData)
                anchors.fill: parent
                active: view.widget !== null
                readonly property rect spot: {
                    const n = view.perches.length
                    if (turn < 0 || !n) return Qt.rect(0, 0, 0, 0)
                    const p = view.perches[turn % n], sharers = Math.ceil((view.standing.length - turn % n) / n), wide = p.width / sharers
                    return Qt.rect(place.x + p.x + wide * Math.floor(turn / n), place.y + p.y, wide, p.height)
                }
                Component.onCompleted: if (fig) setSource(fig.url, { widget: view.widget, desk: view.desk, options: fig.options, still: view.still })
                onLoaded: {
                    if (!(item instanceof DeskFigure)) return console.warn("atom desk: this figure isn't a DeskFigure:", source)
                    item.widget = Qt.binding(() => view.widget)
                    item.desk = Qt.binding(() => view.desk)
                    item.options = Qt.binding(() => one.fig ? one.fig.options : ({}))
                    item.spot = Qt.binding(() => one.spot)
                    item.hovered = Qt.binding(() => hover.hovered)
                    item.still = Qt.binding(() => view.still)
                    item.awake = Qt.binding(() => view.awake)
                }
            }
        }
    }
    readonly property var perches: widget ? widget.perches.filter(p => p.width >= 1) : []
    // the ones that are there (`when`: a switch of their add-on's), by their keys: the same list is no change
    readonly property string keys: ((entry || {}).figures || []).filter(f => Prefs.moduleEnabled(f.addon) && (!f.when || Prefs.moduleOpt(f.addon, f.when))).map(f => f.key).join(" ")
    readonly property var here: keys ? keys.split(" ") : []
    readonly property var standing: here.filter(k => (entry.figures.find(f => f.key === k) || {}).stands !== false)

    // ---- what's near in the picture (atom/depth.py: the whole screen in its own pixels; its alpha is what stands in front), from
    // where the widget says it may be covered
    Loader {
        id: cut
        active: !!view.entry && !!view.entry.mask
        visible: false
        width: view.width; height: view.height
        sourceComponent: Item {
            readonly property bool ready: near.status === Image.Ready || near.status === Image.Error
            Item {
                id: zone
                y: view.widget && view.widget.cutFrom > 0 ? place.y + view.widget.cutFrom : 0
                width: parent.width; height: Math.max(0, parent.height - y)
                clip: true
                Image {
                    id: near
                    // (only this part of it: a whole 4K screen's is 33 MB)
                    readonly property real s: view.screen.scale || 1
                    readonly property int x0: Math.floor(view.origin.x * s)
                    readonly property int y0: Math.floor(view.origin.y * s)
                    sourceClipRect: Qt.rect(x0, y0, Math.min(Math.round(view.screen.w * s), Math.ceil((view.origin.x + view.width) * s)) - x0,
                                            Math.min(Math.round(view.screen.h * s), Math.ceil((view.origin.y + view.height) * s)) - y0)
                    x: x0 / s - view.origin.x; y: y0 / s - view.origin.y - zone.y
                    width: sourceClipRect.width / s; height: sourceClipRect.height / s
                    source: view.entry ? view.entry.mask || "" : ""
                    fillMode: Image.Stretch
                    asynchronous: !view.still
                    cache: false
                }
            }
        }
    }
    ShaderEffectSource { id: cutTex; sourceItem: cut.active ? cut : null; hideSource: true; visible: false; width: view.width; height: view.height }

    // ---- those with only a line to say it in
    readonly property string aside: {
        const out = []
        for (let i = 0; i < briefs.count; i++) { const o = briefs.itemAt(i); if (o && o.item && o.item.line) out.push(o.item.line) }
        return out.join("   ·   ")
    }
    Repeater {
        id: briefs
        model: view.lines.map(e => e.id)
        Loader {
            required property string modelData
            readonly property var mine: view.lines.find(e => e.id === modelData) || null
            visible: false
            Component.onCompleted: if (mine) setSource(mine.url, view.given(mine, true))
            onLoaded: if (item instanceof DeskWidget) view.hand(item, () => mine || ({ options: ({}) }))
        }
    }

    // what a widget starts with, so that nothing in it finds an empty desktop ...
    function given(e, brief) { return { desk: view.desk, options: e.options, at: e, still: view.still, awake: view.awake, brief: brief } }
    // ... and keeps being given
    function hand(item, of) {
        item.desk = Qt.binding(() => view.desk)
        item.options = Qt.binding(() => (of() || {}).options || ({}))
        item.at = Qt.binding(() => of() || ({}))
        item.still = Qt.binding(() => view.still)
        item.awake = Qt.binding(() => view.awake)
    }
}
