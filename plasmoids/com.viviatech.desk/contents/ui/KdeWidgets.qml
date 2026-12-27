import QtQuick
import org.kde.plasma.plasmoid
import Atom
import Atom.Native

// KDE's own widgets on this desktop, for the Customize page: which there are and where they stand (Shell.beside), while that page is open;
// moving one (the Bus, topic "desk": atom/desk/kde.py), which only Plasma's desktop itself can do while it runs; and what one had set, for
// Undo (topic "atombar", as for one on a taskbar: Bar.qml). This applet is in the
// same layout as they are. That layout is Plasma's own and nothing it promises to keep: one that isn't as it was leaves the widgets where
// they are, and KDE's edit mode moves them.
Item {
    id: kw
    required property Item desk                 // the applet
    required property string screenName
    property Item layout: null                  // Plasma's AppletsLayout
    readonly property bool looked: Shell.looking && kw.screenName !== ""

    function find() {
        for (let p = kw.desk.parent; p; p = p.parent) if (p.configKey !== undefined && p.placeHolder !== undefined && p.positionItem !== undefined) return p
        return null
    }
    function boxes() { return kw.layout ? Array.from(kw.layout.children).filter(c => c.applet && c.applet.plasmoid && !/^com\.(viviatech|atom)\./.test(c.applet.plasmoid.pluginName)) : [] }
    // Plasma's frame round one: where one stands is said without it, as in Plasma's scripting (atom/js/desk-kde.js)
    function rim(b) { const i = b.applet.mapToItem(b, 0, 0); return { x: Math.round(i.x), y: Math.round(i.y), w: Math.round(b.width - b.applet.width), h: Math.round(b.height - b.applet.height) } }
    function say() {
        if (!kw.looked) return
        if (!kw.layout) kw.layout = kw.find()
        const some = kw.boxes()
        watched.model = some
        Shell.setBeside(kw.screenName, some.map(b => {
            const at = b.mapToItem(null, 0, 0), a = b.applet.plasmoid
            return { id: a.id, plugin: a.pluginName, name: a.title, icon: String(a.icon || ""), applet: a, x: Math.round(at.x), y: Math.round(at.y), w: Math.round(b.width), h: Math.round(b.height), rim: kw.rim(b) }
        }))
    }
    onLookedChanged: if (kw.looked) kw.say(); else watched.model = []
    Timer { id: soon; interval: 60; onTriggered: { kw.take(); kw.say() } }
    Connections { target: kw.layout; function onChildrenChanged() { soon.restart() } }
    // their "Configure…" leads to the page
    readonly property QtObject doors: { const f = Qt.createComponent("DeskDoors.qml"); return f.status === Component.Ready ? f.createObject(kw, { host: kw }) : null }
    function take() { if (kw.doors) for (const b of kw.boxes()) kw.doors.take(b.applet.plasmoid) }
    Timer { running: !kw.layout && tries < 20; interval: 1000; repeat: true; property int tries: 0; onTriggered: { tries++; kw.layout = kw.find(); if (kw.layout) kw.take() } }      // (the desktop is still coming up)
    Instantiator {
        id: watched
        model: []
        delegate: Connections {
            required property var modelData
            target: modelData
            function onXChanged() { soon.restart() }
            function onYChanged() { soon.restart() }
            function onWidthChanged() { soon.restart() }
            function onHeightChanged() { soon.restart() }
        }
    }

    // ---- moving one: it leaves its cells, goes there, and once Plasma's own animation is over takes the cells it's on
    property var moving: null
    Timer {
        id: land
        interval: 750
        onTriggered: {
            const b = kw.moving
            kw.moving = null
            if (!b) return
            kw.layout.positionItem(b)
            kw.layout.save()
            soon.restart()
        }
    }
    function box(id) {
        if (!kw.layout) kw.layout = kw.find()
        return kw.boxes().find(b => b.applet.plasmoid.id === id) || null
    }
    function tell(id, values) {
        const b = kw.box(id), a = b ? b.applet.plasmoid : null
        if (!a) return
        for (const k in values) a.configuration[k] = values[k]
        a.configuration.writeConfig()
    }
    function place(id, box) {
        const b = kw.box(id)
        if (!b) return
        if (land.running) { land.stop(); land.triggered() }
        const rim = kw.rim(b), o = b.parent.mapFromItem(null, box.x - rim.x, box.y - rim.y)
        kw.layout.releaseSpace(b)
        if (box.w > 0 && box.h > 0) { b.width = Math.min(box.w + rim.w, b.parent.width); b.height = Math.min(box.h + rim.h, b.parent.height) }
        b.x = Math.max(0, Math.min(o.x, b.parent.width - b.width)); b.y = Math.max(0, Math.min(o.y, b.parent.height - b.height))      // (whole on it, else Plasma cuts it to what's free)
        kw.moving = b
        land.restart()
        if (Shell.debug) console.warn("ATOM desk", kw.screenName, "moves", id, "to", Math.round(box.x), Math.round(box.y))
    }
    Connections {
        target: Bus
        function onMessage(topic, data) {
            if (topic === "desk" && data && data.op === "place" && data.screen === kw.screenName) kw.place(Number(data.id), data.box)
            else if (topic === "atombar" && data && data.op === "widget") kw.tell(Number(data.id), data.values || {})
        }
    }
}
