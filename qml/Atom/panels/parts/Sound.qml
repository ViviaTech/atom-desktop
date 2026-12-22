import QtQuick
import QtQuick.Layouts
import org.kde.plasma.private.volume as Vol
import org.kde.plasma.private.mpris as Mpris
import Rice
import "audio.js" as Audio

// The control center's sound (plasma-pa's QML module, MPRIS through Plasma's mpris2 model): the output and, under
// it, the apps playing (one row per app; an app with several streams, like a browser's tabs, opens to one row per
// stream, each named by what it plays: audio.js), then the input with who is listening. Its pill opens the
// devices page (`openDevices`).
//
// The list never changes shape under a slider being dragged: streams that come or go meanwhile wait until it is let
// go (and a stream that ended keeps its row until then). Volumes go up to 150 % when plasma-pa's "Raise maximum
// volume" is set; a value raised elsewhere is kept (Level). Dragging to 0 mutes, up from 0 unmutes, as plasma-pa does.
// `dry` (tests, Shell.debug): nothing is set, each change is logged ("ATOM control volume ...").
Card {
    id: snd
    property bool only: false               // the output's volume alone, no caption
    property bool dry: false
    property Item focusItem: null           // the panel's key focus (a Level shows it on its knob)
    signal openDevices()
    title: only ? "" : "Sound"
    action: only ? "" : "Devices"
    actionIcon: snd.formIcon(snd.sink)
    onActionClicked: snd.openDevices()

    readonly property int normal: 65536                 // PulseAudio's 100 %
    Vol.GlobalConfig { id: conf }
    readonly property real maxVol: conf.raiseMaximumVolume ? 1.5 : 1
    readonly property real step: Math.max(1, conf.volumeStep || 5) / 100
    // the output: never the dummy one PipeWire falls back to when no device is there
    readonly property var sink: { const s = Vol.PreferredDevice.sink; return s && s.name !== "auto_null" ? s : null }
    readonly property var source: { const s = Vol.PreferredDevice.source; return s && s.name !== "auto_null" ? s : null }

    // ------------------------------------------------------------------ setting (or, dry, logging)
    function setVol(po, v) {
        if (!po) return
        const vol = Math.round(Math.max(0, v) * normal)
        if (dry) { console.warn("ATOM control volume", po.name, vol, v <= 0 ? "mute" : ""); return }
        po.volume = vol
        if (v <= 0 && !po.muted) po.muted = true
        else if (v > 0 && po.muted) po.muted = false
    }
    function setMute(po, m) {
        if (!po) return
        if (dry) { console.warn("ATOM control mute", po.name, m); return }
        if (!m && po.volume <= 0) po.volume = Math.round(0.2 * normal)       // (unmuted at 0 would still be silent)
        po.muted = m
    }

    // ------------------------------------------------------------------ names
    // "HyperX QuadCast 2 Analog Stereo" -> "HyperX QuadCast 2"
    function devName(d) {
        if (!d) return ""
        const full = String(d.description || d.name || "")
        const short = full.replace(/\s+(?:(?:analog|digital|pro)\s+)?(?:stereo|mono|surround\s*[\d.]+)(?:\s*\(.*\))?$/i, "").trim()
        return short || full
    }
    // the active port, when there is a choice (Speakers / Headphones)
    function portName(d) {
        if (!d || !d.ports || d.ports.length < 2) return ""
        const p = d.ports[d.activePortIndex]
        return p ? String(p.description || "") : ""
    }
    function formIcon(d) {
        if (!d) return "volume_off"
        const f = String(d.formFactor || "").toLowerCase(), n = (String(d.description || "") + " " + portName(d)).toLowerCase()
        if (f === "headphone" || /headphone/.test(n)) return "headphones"
        if (f === "headset" || f === "hands-free" || /headset/.test(n)) return "headset_mic"
        if (f === "tv" || /hdmi|displayport|\btv\b/.test(n)) return "tv"
        return "speaker"
    }
    function volIcon(d) {
        if (!d || d.muted || d.volume <= 0) return "volume_off"
        return d.volume > normal * 0.6 ? "volume_up" : "volume_down"
    }

    // ------------------------------------------------------------------ the apps
    Instantiator {
        id: inputs
        model: Vol.SinkInputModel {}
        delegate: QtObject {
            required property var model
            readonly property var po: model.PulseObject
            // what names it or moves it to another row: the list is rebuilt (volumes bind directly)
            readonly property bool corked: po ? po.corked : false
            readonly property string name: po ? po.name : ""
            readonly property var props: po ? po.properties : null
            readonly property int device: po ? po.deviceIndex : -1
            onCorkedChanged: snd.restream()
            onNameChanged: snd.restream()
            onPropsChanged: snd.restream()
            onDeviceChanged: snd.restream()
        }
        onObjectAdded: snd.restream()
        onObjectRemoved: snd.restream()
    }
    Instantiator {      // MPRIS players: what an app's stream plays
        id: players
        model: Mpris.Mpris2Model {}
        delegate: QtObject {
            required property var model
            readonly property bool multiplexer: !!model.isMultiplexer
            readonly property string identity: model.identity || ""
            readonly property string desktopEntry: model.desktopEntry || ""
            readonly property int pid: Number(model.instancePid || model.kdePid || 0)
            readonly property string track: model.track || ""
            readonly property bool playing: model.playbackStatus === Mpris.PlaybackStatus.Playing
            onTrackChanged: snd.restream()
            onPlayingChanged: snd.restream()
        }
        onObjectAdded: snd.restream()
        onObjectRemoved: snd.restream()
    }
    Vol.SinkModel { id: sinks }
    onSinkChanged: restream()

    property var objs: ({})                 // stream key -> its PulseObject
    property var info: ({})                 // row id -> { kind, title, sub, icon, keys, n, corked }
    property var open: ({})                 // app key -> its streams show
    property string closing: ""             // the app whose streams are folding away
    property int holds: 0                   // rows being dragged (the list waits)
    property bool stale: false
    ListModel { id: rowsModel }             // { rid, kind, app }: changed in place, so rows keep their delegates
    function restream() { if (!queued) { queued = true; Qt.callLater(rebuild) } }
    property bool queued: false
    function held(on) {
        holds = Math.max(0, holds + (on ? 1 : -1))
        if (holds === 0 && stale) restream()
    }
    function rebuild() {
        queued = false
        if (holds > 0) { stale = true; return }
        stale = false
        const recs = [], o = {}
        for (let i = 0; i < inputs.count; i++) {
            const d = inputs.objectAt(i), p = d ? d.po : null
            if (!p) continue
            const key = String(p.index)
            o[key] = p
            recs.push({ key: key, index: p.index, name: p.name, app: p.client ? p.client.name : "", icon: p.iconName || "",
                        props: p.properties || {}, corked: p.corked, device: p.deviceIndex, virtual: p.virtualStream })
        }
        const pl = []
        for (let i = 0; i < players.count; i++) {
            const d = players.objectAt(i)
            if (d && !d.multiplexer) pl.push({ identity: d.identity, desktopEntry: d.desktopEntry, pid: d.pid, track: d.track, playing: d.playing })
        }
        const devices = {}
        for (let i = 0; i < sinks.rowCount(); i++) {
            const p = sinks.data(sinks.index(i, 0), sinks.role("PulseObject"))
            if (p) devices[p.index] = devName(p)
        }
        const gs = Audio.group(recs, pl, { sink: sink ? sink.index : -1, devices: devices })
        const inf = {}
        for (const g of gs) {
            inf["app:" + g.key] = { kind: "app", title: g.app, sub: g.sub, icon: g.icon, keys: g.streams.map(s => s.key), n: g.streams.length, corked: !g.playing }
            for (const s of g.streams) inf["stream:" + s.key] = { kind: "stream", title: s.title, sub: s.sub, icon: "", keys: [s.key], n: 1, corked: s.corked }
        }
        objs = o
        info = inf
        const want = Audio.rows(gs, open)
        // in place: remove what went, insert what came, move what moved
        const ids = want.map(r => r.id)
        for (let i = rowsModel.count - 1; i >= 0; i--) if (ids.indexOf(rowsModel.get(i).rid) < 0) rowsModel.remove(i)
        for (let i = 0; i < want.length; i++) {
            let j = -1
            for (let k = i; k < rowsModel.count; k++) if (rowsModel.get(k).rid === want[i].id) { j = k; break }
            if (j < 0) rowsModel.insert(i, { rid: want[i].id, kind: want[i].kind, app: want[i].app })
            else if (j !== i) rowsModel.move(j, i, 1)
        }
        if (dry) console.warn("ATOM control apps", JSON.stringify(gs.map(g => ({ app: g.app, sub: g.sub, streams: g.streams.map(s => s.title + (s.sub ? " (" + s.sub + ")" : "")) }))))
    }
    // an app's streams: open at once (they grow in), fold calmly (they shrink away first)
    function toggleApp(key) {
        if (open[key]) { closing = key; foldTimer.restart(); return }
        const o = Object.assign({}, open); o[key] = true; open = o
        rebuild()
    }
    Timer {
        id: foldTimer
        interval: Tokens.base
        onTriggered: { const o = Object.assign({}, snd.open); delete o[snd.closing]; snd.open = o; snd.closing = ""; snd.rebuild() }
    }
    // an app's level moves its streams together, keeping how loud each is next to the others
    function setGroup(pos, ratios, v) {
        for (let i = 0; i < pos.length; i++) setVol(pos[i], v * (ratios && ratios[i] !== undefined ? ratios[i] : 1))
    }
    function muteAll(pos, m) { for (const p of pos) setMute(p, m) }

    // ------------------------------------------------------------------ the input: who is listening
    Instantiator {
        id: recorders
        model: Vol.SourceOutputModel {}
        delegate: QtObject {
            required property var model
            readonly property var po: model.PulseObject
            readonly property bool corked: po ? po.corked : false
            onCorkedChanged: snd.relisten()
        }
        onObjectAdded: snd.relisten()
        onObjectRemoved: snd.relisten()
    }
    property var listeners: []
    function relisten() { Qt.callLater(listen) }
    function listen() {
        const names = []
        for (let i = 0; i < recorders.count; i++) {
            const d = recorders.objectAt(i), p = d ? d.po : null
            if (!p || p.corked || p.virtualStream) continue
            const pr = p.properties || {}
            const id = String(pr["application.id"] || ""), media = String(pr["media.name"] || "")
            // level meters (pavucontrol's, plasma-pa's own) are not someone listening
            if (/pavucontrol|kmix|plasma/i.test(id) || /peak detect/i.test(media)) continue
            const n = (p.client && p.client.name) || pr["application.name"] || p.name
            if (n && names.indexOf(n) < 0) names.push(n)
        }
        if (JSON.stringify(names) !== JSON.stringify(listeners)) listeners = names
    }

    // ------------------------------------------------------------------ the look
    Level {
        id: out
        visible: !!snd.sink
        Layout.fillWidth: true
        pal: snd.pal; ui: snd.ui
        focused: snd.focusItem === out
        icon: snd.volIcon(snd.sink)
        label: snd.devName(snd.sink)
        sub: snd.portName(snd.sink)
        value: snd.sink ? snd.sink.volume / snd.normal : 0
        max: snd.maxVol; step: snd.step
        dim: !!snd.sink && snd.sink.muted
        writable: !!snd.sink && snd.sink.volumeWritable !== false
        onMoved: v => snd.setVol(snd.sink, v)
        onIconClicked: if (snd.sink) snd.setMute(snd.sink, !snd.sink.muted)
    }
    RowLayout {         // no device to play on
        visible: !snd.sink
        Layout.fillWidth: true
        Layout.preferredHeight: snd.u(40)
        spacing: snd.u(12)
        Rectangle {
            implicitWidth: snd.u(36); implicitHeight: implicitWidth; radius: implicitWidth / 2
            color: C.alpha(snd.pal.fg, 0.06)
            Text { anchors.centerIn: parent; text: "volume_off"; color: snd.pal.muted; font.family: Tokens.font.icons; font.pixelSize: snd.u(19) }
        }
        Text {
            Layout.fillWidth: true
            text: "No output device"
            color: snd.pal.muted
            font.family: Tokens.font.ui
            font.pixelSize: snd.u(12)
        }
    }

    Repeater {
        model: snd.only ? null : rowsModel
        delegate: Level {
            id: row
            required property string rid
            required property string kind
            required property string app
            readonly property var inf: snd.info[rid] || ({ title: "", sub: "", icon: "", keys: [], n: 0, corked: false })
            readonly property var pos: inf.keys.map(k => snd.objs[k]).filter(p => !!p && p.volume !== undefined)
            readonly property bool isApp: kind === "app"
            property var ratios: []
            Layout.fillWidth: true
            Layout.leftMargin: snd.u(isApp ? 16 : 40)
            // grows in when it comes, shrinks away when its app folds
            property bool born: false
            property real grow: born && !(kind === "stream" && snd.closing === app) ? 1 : 0
            Behavior on grow { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
            Component.onCompleted: born = true
            Layout.preferredHeight: implicitHeight * grow
            opacity: grow
            clip: grow < 1
            pal: snd.pal; ui: snd.ui
            compact: true
            focused: snd.focusItem === row
            iconSource: isApp ? inf.icon : ""
            icon: dim ? "volume_off" : inf.corked ? "pause" : "graphic_eq"
            label: inf.title
            sub: isApp && inf.n > 1 && snd.open[app] ? inf.n + " streams" : inf.sub
            value: pos.length ? Math.max(...pos.map(p => p.volume)) / snd.normal : 0
            max: snd.maxVol; step: snd.step
            dim: pos.length > 0 && pos.every(p => p.muted)
            writable: pos.some(p => p.volumeWritable !== false && p.hasVolume !== false)
            more: isApp && inf.n > 1
            expanded: !!snd.open[app] && snd.closing !== app
            onOpened: snd.toggleApp(app)
            onBegan: { const top = Math.max(0, ...pos.map(p => p.volume)); ratios = pos.map(p => top > 0 ? p.volume / top : 1) }
            onMoved: v => snd.setGroup(pos, ratios, v)
            onIconClicked: snd.muteAll(pos, !dim)
            onHoldingChanged: snd.held(holding)
            Component.onDestruction: if (holding) snd.held(false)
        }
    }

    Level {
        id: mic
        visible: !!snd.source && !snd.only
        Layout.fillWidth: true
        Layout.topMargin: snd.u(4)
        pal: snd.pal; ui: snd.ui
        focused: snd.focusItem === mic
        icon: !snd.source || snd.source.muted ? "mic_off" : "mic"
        label: snd.devName(snd.source)
        sub: snd.listeners.length ? "in use · " + snd.listeners.join(", ") : ""
        value: snd.source ? snd.source.volume / snd.normal : 0
        max: snd.maxVol; step: snd.step
        dim: !!snd.source && snd.source.muted
        writable: !!snd.source && snd.source.volumeWritable !== false
        onMoved: v => snd.setVol(snd.source, v)
        onIconClicked: if (snd.source) snd.setMute(snd.source, !snd.source.muted)
    }
}
