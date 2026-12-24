import QtQuick
import QtQuick.Layouts
import QtCore
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.private.volume as Vol
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.bluezqt as BluezQt
import org.kde.plasma.private.batterymonitor as Batt
import org.kde.notificationmanager as NM
import org.kde.plasma.workspace.dbus as DBus
import Atom
import Rice
import "parts"
import "parts/walk.js" as Walk
import "parts/hdr.js" as Hdr
import "parts/quiet.js" as Quiet
import "parts/order.js" as Order
import "parts/devices.js" as Bt

// The control center (the status island's panel), one mosaic that keeps its places:
//   the header  the battery or the date, then arrange, the clipboard, Game Keeper, settings, power;
//   the mosaic  Wi-Fi and Bluetooth as wide tiles with their names, the other switches as labelled circles (Do Not Disturb,
//               night light, a VPN, airplane mode, the power profile, the battery saver, TV focus, HDR, modules' own), and
//               beside them this screen's brightness and the volume as two tall sliders, each with its way on (the other
//               screens; the sound devices);
//   the extras  only while there's something: what's playing, the apps' volumes (parts/Sound.qml), the room's lights (their
//               pill: the Room panel). They come between the header and the mosaic on a bottom taskbar (the sheet grows
//               up: what's learned stays put), under it on a top one; when the screen isn't tall enough, the last two go
//               beside it.
// The light one (kind "quick": Quick settings, or the status island's own setting) is the mosaic with its first three
// circles, and "All controls", which grows it into the whole.
// Which switches show and in what order: the pencil's page (parts/Arrange.qml), settings control.order and control.hidden.
// Wi-Fi (parts/Networks.qml), Bluetooth (parts/Devices.qml), Do Not Disturb's times, the VPNs, the screens, HDR (when several
// HDR-capable screens are lit) and the sound devices open their own page in place (the sheet reshapes around it, as narrow as
// the page's column: no empty glass either side; the main page, a full width, slides out clipped). Esc steps
// back, then closes. Under Shell.debug (the nested tests) nothing applies: radios, toggles, volumes and
// brightness only log ("ATOM control run ...", "ATOM control volume ..."): they are the user's REAL ones. (With a stand-in
// NetworkManager and BlueZ on the test's own bus, tools/nested/radios.py, Shell.standInRadios lets those two really run.)
FocusScope {
    id: cc
    property RicePalette ricePalette: null
    property string screenName: ""
    property real ui: 1
    property string kind: ""
    property var args: ({})
    readonly property RicePalette pal: ricePalette
    function u(n) { return Math.round(n * ui) }

    readonly property real colW: u(470)
    readonly property bool light: kind === "quick"
    property real maxHeight: 100000             // the room the sheet has (Sheet.qml sets it)
    property bool fromTop: false                // it hangs from a taskbar at the top
    // everything in one column, or the extras beside the mosaic: on the side away from its island, so the mosaic stays put
    readonly property bool wide: extras.any && head.implicitHeight + (musicCard.shows ? musicCard.implicitHeight + main.spacing : 0) + extras.implicitHeight + mosaic.implicitHeight + 2 * main.spacing > maxHeight
    readonly property bool islandLeft: !!Shell.anchor && Shell.anchor.x + Shell.anchor.width / 2 < Screen.virtualX + Screen.width / 2
    readonly property real w: wide ? 2 * colW + u(20) : colW
    property string page: ""                    // "" (main), "wifi", "bt", "dnd", "vpn", "screens", "audio", "hdr", "arrange"
    implicitWidth: page === "" ? w : pageCol.width
    implicitHeight: page === "" ? main.implicitHeight : pageCol.fullHeight
    Behavior on implicitHeight { enabled: false }

    function enter() {
        page = ""; keyed = false; grabbed = null; focusItem = null; hintGone(null)
        night.read(); tick++
        if (!saveSoon.running) arrangeWant = null
        if (!light) { room.refresh(); tvProbe(); hdrProbe() }
        forceActiveFocus()
    }
    function back() { page = "" }

    // ------------------------------------------------------------------ the keys (and a game pad: D-pad, A, B, X, LB/RB)
    // The focus walks the panel's stops: every shown item with `focusStop` (the tiles, the circles, the levels, the cards'
    // pills, the round buttons, the pages' rows), each with activate() (Enter, Space, the pad's A: a toggle, a mute, a
    // button), maybe menu() (the Menu key, the pad's X: a tile's page, an app's streams, the tall volume's mute) and, a
    // level, stepBy() (Left/Right). Up/Down go to the nearest stop that way in the same column (`stopCol` of the block it's
    // in; -1: a row across them all); Left/Right too, across the columns, unless a level has the focus (it steps instead).
    // A tall slider is passed over until Enter picks it up (`grabbed`): then Up/Down change it, until Enter or Esc puts it
    // down; a row of the arranging page is picked up with the Menu key. Tab and Ctrl+Tab (the pad's RB) go to the next group,
    // Shift+Tab (LB) back. The first key only shows where the focus is. The ring is Rice's Selector (the user's style)
    // and shows only while the keys are in use: the pointer moving hides it. Esc steps back from a page (the focus
    // returns to what opened it), then closes. A field being typed in (parts/Field.qml) has the keys to itself, and gives
    // them back with Up, Down, Tab, Enter and Esc.
    property Item focusItem: null
    property bool keyed: false
    property Item opener: null
    property Item grabbed: null
    onPageChanged: {
        grabbed = null
        hintGone(null)
        focusName = ""
        if (Shell.debug) console.warn("ATOM control page", page || "main")
        if (page !== "") { opener = focusItem; focusItem = null }
        else { focusItem = opener; opener = null }
        Qt.callLater(cc.refocus, "appear")
    }
    readonly property Item stopRoot: page === "" ? main : pageCol
    function stopsIn(root) {
        const out = []
        const walk = it => {
            const kids = it.children
            for (let i = 0; i < kids.length; i++) {
                const c = kids[i]
                if (!c.visible || c.opacity < 0.5) continue
                if (c.focusStop === true) out.push(c)
                else walk(c)
            }
        }
        walk(root)
        return out
    }
    function boxOf(it) { return it.mapToItem(cc, 0, 0, it.width, it.height) }
    // the column and the group a stop is in: the block of the page around it that says so (`stopCol`)
    function placeOf(it) {
        for (let c = it; c && c !== cc.stopRoot; c = c.parent) if (c.stopCol !== undefined) return { col: c.stopCol, group: c }
        return { col: 0, group: cc.stopRoot }
    }
    function home() {
        const ss = stopsIn(stopRoot)
        if (page === "") return ss.find(s => s.stopKind === "tile") || ss[0] || null
        return ss.find(s => s.stopKind === "row" && s.on) || ss.find(s => s.stopKind !== "button" && s.stopKind !== "field") || ss[2] || ss[0] || null
    }
    function refocus(how) {
        if (!stopRoot.visible) return           // (a page fading in: its stops show once it does, see below)
        const ss = stopsIn(stopRoot)
        if (!focusItem || ss.indexOf(focusItem) < 0) {
            // (a field that went: back to the row it was in; a row made anew: the one of its name)
            let up = focusItem ? focusItem.parent : null
            while (up && ss.indexOf(up) < 0) up = up.parent
            focusItem = up || (focusName ? ss.find(s => nameOf(s) === focusName) : null) || home()
        }
        relens(how || "jump")
    }
    property string focusName: ""
    function nameOf(it) { return String(it.label || it.title || it.stopLabel || "") }
    // the keys come back from a field, or go to one
    function takeKeys() { cc.forceActiveFocus(); refocus("key") }
    readonly property Item typingIn: { const a = cc.Window.activeFocusItem; return a && a.parent && a.parent.stopKind === "field" ? a.parent : null }
    onTypingInChanged: if (typingIn) { focusItem = typingIn; relens("key") }
    Connections {
        target: cc.stopRoot
        function onVisibleChanged() { if (cc.stopRoot.visible) Qt.callLater(cc.refocus, "appear") }
    }
    // the nearest stop from `from` in a direction (parts/walk.js), the next or previous group's first stop
    function neighbour(from, dx, dy) {
        const ss = stopsIn(stopRoot).filter(s => s !== from)
        const i = Walk.nearest(boxOf(from), placeOf(from).col, ss.map(s => ({ box: boxOf(s), col: placeOf(s).col })), dx, dy, cc.u(2))
        return i >= 0 ? ss[i] : null
    }
    function nextGroup(dir) {
        const groups = []
        for (const s of stopsIn(stopRoot)) {
            const pl = placeOf(s)
            let e = groups.find(x => x.g === pl.group)
            if (!e) { e = { g: pl.group, col: pl.col, stops: [] }; groups.push(e) }
            e.stops.push(s)
        }
        groups.forEach(e => { e.y = Math.min(...e.stops.map(s => boxOf(s).y)) })
        const order = Walk.readingOrder(groups).map(i => groups[i])
        const at = focusItem ? order.findIndex(e => e.stops.indexOf(focusItem) >= 0) : -1
        const i = Walk.stepGroup(at, order.length, dir)
        if (i < 0) return null
        return order[i].stops.slice().sort((p, q) => boxOf(p).y - boxOf(q).y || boxOf(p).x - boxOf(q).x)[0]
    }
    function go(it) { if (it) { focusItem = it; relens("key") } }
    function put() { grabbed = null }
    Keys.onPressed: event => { if (!typingIn) event.accepted = press(event.key) }
    function press(k) {
        if (k === Qt.Key_Escape) {
            if (grabbed) { put(); return true }
            if (page) { back(); return true }
            return false
        }
        const known = [Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right, Qt.Key_Tab, Qt.Key_Backtab,
                       Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space, Qt.Key_Menu].indexOf(k) >= 0
        if (!known) return false
        const ss = stopsIn(stopRoot)
        if (!keyed || !focusItem || ss.indexOf(focusItem) < 0) {
            // the first key shows where the focus is (Tab already goes on)
            if (!focusItem || ss.indexOf(focusItem) < 0) focusItem = home()
            const was = keyed
            keyed = true                // (the ring shows: onKeyedChanged)
            if (was) relens("appear")
            if (k !== Qt.Key_Tab && k !== Qt.Key_Backtab) return true
        }
        const f = focusItem
        if (!f) return true
        const enter = k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space
        if (grabbed) {
            if (grabbed === f && (k === Qt.Key_Up || k === Qt.Key_Down)) { f.stepBy(k === Qt.Key_Up ? 1 : -1); relensSoon.restart(); return true }
            put()
            if (enter || (k === Qt.Key_Menu && f.stopKind === "mover")) return true
        }
        const steps = f.stopKind === "level" && f.writable !== false
        if (k === Qt.Key_Up) go(neighbour(f, 0, -1))
        else if (k === Qt.Key_Down) go(neighbour(f, 0, 1))
        else if (k === Qt.Key_Left) { if (steps) f.stepBy(-1); else go(neighbour(f, -1, 0)) }
        else if (k === Qt.Key_Right) { if (steps) f.stepBy(1); else go(neighbour(f, 1, 0)) }
        else if (k === Qt.Key_Tab) go(nextGroup(1))
        else if (k === Qt.Key_Backtab) go(nextGroup(-1))
        else if (k === Qt.Key_Menu) { if (f.stopKind === "mover") { if (f.holds) grabbed = f } else if (f.menu) f.menu() }
        else if (f.stopKind === "pillar") { if (f.usable) grabbed = f }
        else if (f.activate) f.activate()
        relensSoon.restart()
        return true
    }
    onGrabbedChanged: if (Shell.debug) console.warn("ATOM control", grabbed ? "picked up " + (grabbed.stopLabel || "") : "put down")
    // the pointer moving hides the ring (by its place on the screen: a still pointer under a reshaping sheet doesn't)
    HoverHandler {
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.scenePosition
            if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) > 3) { if (last.x >= 0) { cc.keyed = false; cc.put() } last = p }
        }
    }
    onKeyedChanged: {
        if (Shell.debug) console.warn("ATOM control keys", keyed ? "on" : "off")
        if (keyed) Reader.stop(focusItem)
        relens("appear")
    }
    onFocusItemChanged: {
        hintGone(null)
        if (grabbed && grabbed !== focusItem) put()
        if (!focusItem) { relens("jump"); if (keyed) Qt.callLater(cc.refocus, "key"); return }
        focusName = nameOf(focusItem)
        if (keyed) Reader.stop(focusItem)
        if (keyed && focusItem.hint) hintOn(focusItem)
        if (Shell.debug) console.warn("ATOM control focus", focusItem.stopKind, JSON.stringify(focusName))
    }

    // the ring: on its stop, following it while the panel reshapes (rows growing in, a page)
    Selector { id: sel; style: Prefs.selectorStyle; unit: cc.u(1) }
    function relens(how) {
        const it = focusItem
        if (!keyed || !it || !it.visible) { sel.hide(); return }
        reveal(it)
        const r = boxOf(it.ringItem || it)
        if (!(r.width > 0) || !(r.height > 0)) return
        const g = cc.u(4)
        const ring = it.ringItem || it
        const rad = ring.radius !== undefined ? ring.radius : Math.min(r.height / 2, cc.u(16))
        sel.place({ x: r.x - g, y: r.y - g, w: r.width + 2 * g, h: r.height + 2 * g, radius: rad + g }, how || "key", it, 0, true)
    }
    Timer { id: relensSoon; interval: Tokens.slow; onTriggered: cc.relens("key") }
    // scrolled into what shows, where a page or the whole is taller than its room
    function reveal(it) {
        const f = page === "" ? mainView : pageView
        if (!f.interactive) return
        let inside = false
        for (let c = it; c; c = c.parent) if (c === f.contentItem) { inside = true; break }
        if (!inside) return
        const r = it.mapToItem(f.contentItem, 0, 0, it.width, it.height), g = cc.u(10)
        const y = Math.max(0, Math.min(f.contentHeight - f.height, Math.max(r.y + r.height + g - f.height, Math.min(f.contentY, r.y - g))))
        if (Math.abs(y - f.contentY) > 0.5) f.contentY = y
    }

    // ------------------------------------------------------------------ the name of a button that is only an icon, after a short rest
    property Item hintAt: null
    function hintOn(it) { hintAt = it; hintSoon.restart() }
    function hintGone(it) { if (!it || hintAt === it) { hintAt = null; hintSoon.stop(); tip.up = false } }
    Timer { id: hintSoon; interval: 450; onTriggered: if (cc.hintAt && cc.hintAt.visible) tip.show(cc.hintAt) }
    Connections {
        target: cc.focusItem
        ignoreUnknownSignals: true
        function onYChanged() { cc.relens("key"); relensSoon.restart() }
        function onHeightChanged() { cc.relens("key"); relensSoon.restart() }
    }
    onImplicitHeightChanged: relens("key")

    // ------------------------------------------------------------------ the system
    RiceShell { id: sh; onNewData: (source, data) => {
        if (source.indexOf("#night") >= 0) { night.read(); nightRecheck.restart() }
        if (source.indexOf("#hdr-probe") >= 0) {
            if (cc.hdrProbeGen === cc.hdrGen && !cc.hdrBusy && data["stdout"]) hdrFile.take(String(data["stdout"]))
        }
        if (source.indexOf("#hdr-set") >= 0) {
            hdrTimeout.stop()
            if (data["stdout"]) hdrFile.take(String(data["stdout"]))
            cc.hdrWant = ({})
        }
        const mod = source.match(/#module-([a-z0-9_-]+)$/)
        if (mod) cc.moduleDone(mod[1])
        disconnectSource(source) } }
    function run(cmd, tag) { sh.connectSource(cmd + " #" + (tag || "run")) }
    // a toggle's action, or under Shell.debug only its name in the log (nested tests drive the real system)
    function act(what, fn) {
        if (Shell.debug) { console.warn("ATOM control run", what); return }
        fn()
    }
    // ...the radios' (a test may have its own NetworkManager and BlueZ: then they really run)
    function radio(what, fn) {
        if (Shell.debug) console.warn("ATOM control run", what)
        if (!Shell.debug || Shell.standInRadios) fn()
    }
    // Atom Settings at a page, through Atom's settings router (by path: the session's PATH may not have its shims)
    function settings(page) { run('"$HOME/.config/plasma-rice/bin/systemsettings"' + (page ? " " + page : ""), "settings") }

    PlasmaNM.EnabledConnections { id: radios }
    PlasmaNM.WirelessStatus { id: wifiStatus }
    PlasmaNM.AvailableDevices { id: cards }
    PlasmaNM.Handler { id: nmHandler }
    PlasmaNM.NetworkModel { id: nets }
    // the network it's on, by its own name (a cable has none here)
    readonly property string netName: String(wifiStatus.wifiSSID || "")
    // the VPNs set up here (WireGuard ones too): [{ name, path, dev, spec, on, busy }]
    property var vpns: []
    Instantiator {
        id: vpnRows
        model: nets
        delegate: QtObject {
            required property var model
            readonly property bool vpn: model.Type === PlasmaNM.Enums.Vpn || model.Type === 19      // (NetworkManagerQt's WireGuard: the enum here stops before)
            readonly property string key: vpn ? [model.ConnectionPath, model.Name, model.ConnectionState, model.DevicePath].join("|") : ""
            onKeyChanged: Qt.callLater(cc.reVpn)
        }
        onObjectAdded: Qt.callLater(cc.reVpn)
        onObjectRemoved: Qt.callLater(cc.reVpn)
    }
    function reVpn() {
        const out = []
        for (let i = 0; i < vpnRows.count; i++) {
            const o = vpnRows.objectAt(i), m = o ? o.model : null
            if (!o || !o.vpn || !m.ConnectionPath) continue
            const st = m.ConnectionState
            out.push({ name: String(m.ItemUniqueName || m.Name), path: m.ConnectionPath, dev: String(m.DevicePath || ""), spec: String(m.SpecificPath || ""),
                       on: st === PlasmaNM.Enums.Activated, busy: st === PlasmaNM.Enums.Activating })
        }
        out.sort((p, q) => p.name.localeCompare(q.name))
        if (JSON.stringify(out) !== JSON.stringify(vpns)) vpns = out
    }
    readonly property var vpnOn: vpns.filter(v => v.on || v.busy)
    function flipVpn(v) {
        if (v.on || v.busy) radio("vpn off " + v.name, () => nmHandler.deactivateConnection(v.path, v.dev))
        else radio("vpn on " + v.name, () => nmHandler.activateConnection(v.path, v.dev, v.spec))
    }
    readonly property bool airplane: PlasmaNM.Configuration.airplaneModeEnabled === true

    readonly property var bt: BluezQt.Manager

    Batt.PowerProfilesControl { id: profiles; isSilent: true }
    readonly property var profileNames: ({ "power-saver": "Power saver", "balanced": "Balanced", "performance": "Performance" })
    readonly property var profileIcons: ({ "power-saver": "eco", "balanced": "balance", "performance": "speed" })

    NM.Settings { id: notifySettings }
    property int tick: 0                        // (Do Not Disturb's end: asked again when it comes)
    readonly property var dndUntil: notifySettings.notificationsInhibitedUntil
    readonly property bool dnd: { void tick; return Quiet.on(dndUntil, new Date()) }
    readonly property string dndLabel: { void tick; return Quiet.label(dndUntil, new Date(), cc.clock, d => Region.date(d, "ddd")) }
    function clock(d) { return Region.time(d) }
    Timer { running: cc.visible && cc.dnd && !Quiet.forever(cc.dndUntil, new Date()); interval: cc.dnd ? Math.max(1000, Math.min(86400000, cc.dndUntil - new Date() + 500)) : 1000; onTriggered: cc.tick++ }
    function setDnd(until) {
        notifySettings.notificationsInhibitedUntil = until || undefined
        if (!until) notifySettings.revokeApplicationInhibitions()
        notifySettings.save()
    }

    // night light: KWin's, switched in its config (it may not be set up at all yet). KWin's night light
    // reloads only on a KConfigWatcher notification (--notify), not on /KWin reconfigure; the key is
    // deleted first so the write always counts as a change and notifies even when the file already held
    // the wanted value but KWin didn't (a write without --notify left them apart once).
    QtObject {
        id: night
        property bool on: false
        function read() {
            const r = DBus.SessionBus.asyncCall({ service: "org.kde.KWin", path: "/org/kde/KWin/NightLight", iface: "org.freedesktop.DBus.Properties",
                member: "Get", arguments: [new DBus.string("org.kde.KWin.NightLight"), new DBus.string("running")], signature: "(ss)" })
            r.finished.connect(() => { if (!r.isError) night.on = r.value === true; r.destroy() })
        }
        function set(want) {
            on = want
            cc.run("kwriteconfig6 --file kwinrc --group NightColor --key Active --delete"
                   + " && kwriteconfig6 --file kwinrc --group NightColor --key Active " + (want ? "true" : "false") + " --notify", "night")
        }
    }
    // KWin handles the notification on its own time: read again a moment after the write's answer
    Timer { id: nightRecheck; interval: 700; onTriggered: night.read() }

    // the battery (laptops), the rice's battery saver: its tile shows only on battery (or while it is still on)
    P5Support.DataSource {
        engine: "powermanagement"; connectedSources: ["Battery", "AC Adapter"]
        onNewData: (s, d) => { if (s === "AC Adapter") cc.ac = d; else cc.batt = d }
    }
    property var batt: ({})
    property var ac: ({})
    readonly property bool hasBattery: batt["Has Battery"] === true
    readonly property bool unplugged: hasBattery && ac["Plugged in"] === false
    readonly property int charge: Number(batt["Percent"]) || 0
    readonly property bool charging: batt["State"] === "Charging" || batt["State"] === "FullyCharged"
    WatchedJson {
        id: saverFile
        path: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.local/state/rice/battery-saver.json"
    }
    readonly property bool saverOn: !!(saverFile.value && saverFile.value.on)

    // TV focus mode (bin/tv-focus.py): only the TV stays lit. Its tile shows while it is on, or while a TV is
    // there and switching would do something (tv-present.json: displayd refreshes it after every screen change,
    // each opening of this panel probes again in the background, so the tile is there at once, never late)
    readonly property string stateDir: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.local/state/rice"
    WatchedJson { id: tvFocusFile; path: cc.stateDir + "/tv-focus.json" }
    WatchedJson { id: tvPresentFile; path: cc.stateDir + "/tv-present.json" }
    // (on = TV focus on, or the TV lit alone with it off: a power blip once lost its saved layout, and a tile hidden
    // then left no way back to the desk screens; `off` lights them where KWin last had them)
    readonly property bool tvOn: !!(tvFocusFile.value && tvFocusFile.value.on) || !!(tvPresentFile.value && tvPresentFile.value.alone)
    readonly property var tvSeen: tvPresentFile.value && tvPresentFile.value.tv ? tvPresentFile.value.tv : null
    readonly property bool tvReady: !!(tvPresentFile.value && tvPresentFile.value.ready)
    readonly property string tvScript: 'python3 "$HOME/.config/plasma-rice/bin/tv-focus.py" '
    // (nested tests: the probe would write the REAL tv-present.json from the nested screens, the switch would
    // reach the real state file: both only logged)
    function tvProbe() { if (!Shell.debug) cc.run(cc.tvScript + "probe", "tvprobe") }
    function tvFocus(on) {
        // the screens rearrange under the panel (the desk ones go dark): it gets out of the way first
        Shell.close()
        if (Shell.debug) { console.warn("ATOM tv-focus run", on ? "on" : "off"); return }
        cc.run(cc.tvScript + (on ? "on" : "off"), "tvfocus")
    }

    // HDR (rice.py hdr, atom/displays.py): every enabled HDR-capable display. hdr.json is refreshed on screen
    // changes (reconcile) and probed in the background on open, so the tile shows at once; with several
    // HDR-capable displays lit, its chevron opens a page to switch each one on its own.
    WatchedJson { id: hdrFile; path: cc.stateDir + "/hdr.json" }
    property var hdrWant: ({})                  // connector -> desired state until kscreen-doctor answers
    property int hdrGen: 0
    property int hdrProbeGen: 0
    readonly property bool hdrBusy: Object.keys(hdrWant).length > 0
    Timer { id: hdrTimeout; interval: 6000; onTriggered: { cc.hdrWant = ({}); hdrFile.read() } }
    readonly property var hdrRawScreens: hdrFile.value && Array.isArray(hdrFile.value.screens) ? hdrFile.value.screens : []
    readonly property int hdrTotal: hdrFile.value && hdrFile.value.total !== undefined ? Number(hdrFile.value.total) : hdrRawScreens.length
    readonly property var hdrScreens: Hdr.screens(hdrRawScreens, hdrWant, screenName)
    readonly property string hdrKeysStr: JSON.stringify(hdrScreens.map(s => s.connector))
    readonly property var hdrConnectors: JSON.parse(hdrKeysStr)
    readonly property bool hdrOn: hdrScreens.some(s => s.hdr)
    readonly property string hdrSub: Hdr.subtitle(hdrScreens, hdrTotal)
    function hdrProbe() {
        if (Shell.debug) return
        hdrProbeGen = hdrGen
        cc.run('"$HOME/.config/plasma-rice/rice.py" hdr probe', "hdr-probe")
    }
    function setHdr(conns, on) {
        if (hdrBusy) return
        const clean = conns.filter(c => /^[A-Za-z0-9._-]+$/.test(c))
        if (!clean.length) return
        cc.act("hdr " + (on ? "on " : "off ") + clean.join(" "), () => {
            hdrGen++
            const next = Object.assign({}, hdrWant)
            for (const c of clean) next[c] = on
            hdrWant = next
            hdrTimeout.restart()
            sh.exec("hdr-set", [sh.home + "/.config/plasma-rice/rice.py", "hdr", on ? "on" : "off"].concat(clean))
        })
    }
    function toggleHdr() {
        const plan = Hdr.togglePlan(hdrScreens)
        if (plan) setHdr(plan.connectors, plan.on)
    }

    // the room's lights (Atom RoomLight, shared with the status island's button and the Room panel)
    readonly property var room: RoomLight
    onVisibleChanged: RoomLight.watch("control/" + screenName, visible)
    Component.onDestruction: RoomLight.watch("control/" + screenName, false)
    function openRoom() { Shell.open("room", cc.screenName, Shell.anchor) }
    function openAll() { Shell.open("control", cc.screenName, Shell.anchor, { from: "quick" }) }
    // modules' quick toggles, from the palette (`_control.tiles`, written by rice.py from the manifests); the
    // key string keeps the Repeater's tiles across palette rewrites that don't change them
    readonly property string moduleTilesKey: JSON.stringify(pal && pal.values._control && pal.values._control.tiles ? pal.values._control.tiles : [])
    readonly property var moduleTiles: JSON.parse(moduleTilesKey)
    property var moduleWant: ({})               // id -> the state asked for, until rice.py answers
    function setModule(id, on) {
        if (!/^[a-z0-9_-]+$/.test(id)) return
        const next = Object.assign({}, moduleWant); next[id] = on; moduleWant = next
        cc.run('"$HOME/.config/plasma-rice/rice.py" modules ' + (on ? "enable " : "disable ") + id, "module-" + id)
    }
    function moduleDone(id) {
        if (moduleWant[id] === undefined) return
        const next = Object.assign({}, moduleWant); delete next[id]; moduleWant = next
    }
    readonly property string roomExtraKey: JSON.stringify(RoomLight.extraLights.map(l => l.id))
    readonly property var roomExtraIds: JSON.parse(roomExtraKey)
    NowPlaying { id: music; ticking: false }

    // ------------------------------------------------------------------ the switches: what each says and does now
    // id -> { name (in the arranging list), icon, label, on, more (it has a page), busy, here (it can show now), why (when it
    // can't), must (it shows whatever was chosen: the way back out), press(), open() }
    readonly property var sw: {
        const o = {}
        o.dnd = { name: "Do Not Disturb", icon: dnd ? "do_not_disturb_on" : "notifications", label: dndLabel, on: dnd, more: true, here: true,
                  press: () => act("dnd " + (dnd ? "off" : "on"), () => setDnd(dnd ? null : Quiet.options(new Date()).pop().until)), open: () => page = "dnd" }
        o.night = { name: "Night light", icon: "nightlight", label: "Night light", on: night.on, here: true, press: () => act("night", () => night.set(!night.on)) }
        o.vpn = { name: "VPN", icon: "vpn_key", label: vpnOn.length === 1 ? vpnOn[0].name : vpnOn.length ? vpnOn.length + " VPNs" : vpns.length === 1 ? vpns[0].name : "VPN", on: vpnOn.length > 0,
                  busy: vpnOn.some(v => v.busy), more: vpns.length > 1, here: vpns.length > 0, why: "shows once one is set up",
                  press: () => { if (vpnOn.length) vpnOn.forEach(v => flipVpn(v)); else if (vpns.length === 1) flipVpn(vpns[0]); else page = "vpn" }, open: () => page = "vpn" }
        o.airplane = { name: "Airplane mode", icon: airplane ? "flight" : "airplanemode_inactive", label: "Airplane mode", on: airplane, here: airplane || (hasBattery && cards.wirelessDeviceAvailable),
                       why: "shows on laptops", press: () => act("airplane " + (airplane ? "off" : "on"), () => { nmHandler.enableAirplaneMode(!airplane); PlasmaNM.Configuration.airplaneModeEnabled = !airplane }) }
        const profs = (profiles.profiles || []).map(x => x.Profile || x.profile || x), prof = profiles.activeProfile || "balanced"
        o.power = { name: "Power profile", icon: profileIcons[prof] || "balance", label: profileNames[prof] || prof, on: prof !== "balanced", here: profs.length > 0, why: "not on this computer",
                    press: () => {       // power saver -> balanced -> performance -> power saver
                        const order = ["power-saver", "balanced", "performance"].filter(p => profs.indexOf(p) >= 0), next = order[(order.indexOf(prof) + 1) % order.length]
                        if (next) act("profile " + next, () => profiles.setProfile(next))
                    } }
        o.saver = { name: "Battery saver", icon: "eco", label: "Battery saver", on: saverOn, here: unplugged || saverOn, must: saverOn, why: "shows on battery",
                    press: () => { if (saverOn || unplugged) act("battery-saver", () => run('python3 "$HOME/.config/plasma-rice/bin/battery-saver.py" ' + (saverOn ? "off" : "on"))) } }
        // (while on it always shows, even with the feature switched off since: the way back)
        o.tv = { name: "TV focus", icon: "tv", label: "TV focus", on: tvOn, here: tvOn || (tvReady && Prefs.moduleEnabled("tv_focus", true)), must: tvOn, why: "shows with a TV plugged in", press: () => tvFocus(!tvOn) }
        o.hdr = { name: "HDR", icon: hdrOn ? "hdr_on" : "hdr_off", label: "HDR", on: hdrOn, busy: hdrBusy, more: hdrScreens.length > 1, here: hdrScreens.length > 0, why: "shows with an HDR screen",
                  press: () => toggleHdr(), open: () => page = "hdr" }
        for (const m of moduleTiles) {      // modules' own quick toggles (manifest ui.control_tile): the whole module on or off
            // the answer shows at once; the settings file catches up when rice.py has written it
            const id = m.id, shown = moduleWant[id] !== undefined ? moduleWant[id] : Prefs.moduleEnabled(id, m.default)
            o["module:" + id] = { name: m.label, icon: shown ? m.icon : m.offIcon, label: m.label, on: shown, busy: moduleWant[id] !== undefined, here: true,
                                  press: () => act("module " + id, () => setModule(id, !shown)) }
        }
        return o
    }
    // their order and which ones show (settings control: rice.py settings patch); what's just been arranged shows at once
    property var arrangeWant: null
    readonly property var arranged: arrangeWant || Prefs.value.control || ({})
    readonly property var order: Order.arrange(["dnd", "night", "vpn", "airplane", "power", "saver", "tv", "hdr"].concat(moduleTiles.map(m => "module:" + m.id)), arranged.order, arranged.hidden)
    function wears(id) { return !Array.isArray(arranged.hidden) || arranged.hidden.indexOf(id) < 0 }
    // (a string: the circles keep their items while only what they say changes)
    readonly property string roundKey: { const ids = order.filter(e => sw[e.id] && sw[e.id].here && (e.shown || sw[e.id].must)).map(e => e.id); return JSON.stringify(light ? ids.slice(0, 3) : ids) }
    readonly property var rounds: JSON.parse(roundKey)
    readonly property var arrangeItems: page !== "arrange" ? [] : [
        { id: "wifi", icon: "wifi", label: "Wi-Fi", note: "always first", shown: wears("wifi"), fixed: true },
        { id: "bt", icon: "bluetooth", label: "Bluetooth", note: "", shown: wears("bt"), fixed: true }
    ].concat(order.map(e => ({ id: e.id, icon: sw[e.id].icon, label: sw[e.id].name, note: sw[e.id].here ? "" : sw[e.id].why || "", shown: e.shown, fixed: false })))
    function arrange(change) {
        arrangeWant = Object.assign({ order: order.map(e => e.id), hidden: Array.isArray(arranged.hidden) ? arranged.hidden : [] }, change)
        saveSoon.restart()
    }
    Timer {
        id: saveSoon
        interval: 600
        onTriggered: {
            const w = cc.arrangeWant
            if (!w) return
            const patch = JSON.stringify({ control: { order: w.order.length ? w.order : null, hidden: w.hidden.length ? w.hidden : null } })
            if (Shell.debug) { console.warn("ATOM control arranged", patch); return }
            sh.exec("arrange", [sh.home + "/.config/plasma-rice/rice.py", "settings", "patch", patch])
        }
    }

    // a list page's caption (Output, Input)
    component Caption: Text {
        property var pal
        property real ui: 1
        Layout.topMargin: Math.round(6 * ui)
        Layout.leftMargin: Math.round(4 * ui)
        color: pal.fgDim
        font.family: Tokens.font.ui
        font.weight: Font.DemiBold
        font.pixelSize: Math.round(11 * ui)
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 0.6
    }

    SelectorLayer {             // the focus ring's glow, under the content
        selector: sel
        anchors.fill: parent
        visible: cc.keyed && !!cc.focusItem
        part: "glow"
        glow: C.alpha(cc.pal.primary, 0.3); blur: cc.u(22); spread: cc.u(1)
    }

    // ------------------------------------------------------------------ the main page
    Flickable {
      id: mainView
      anchors.fill: parent
      contentWidth: width
      contentHeight: main.implicitHeight
      interactive: cc.page === "" && contentHeight > height + 1
      clip: interactive
      boundsBehavior: Flickable.StopAtBounds
      visible: main.opacity > 0.01
    Item {
        id: main
        readonly property real spacing: cc.u(12)
        x: Math.round((mainView.width - width) / 2)       // (centred: the sheet narrows round a page as this fades out)
        width: cc.w
        height: implicitHeight
        implicitHeight: Math.max(mainCol.implicitHeight, cc.wide ? extras.implicitHeight : 0)
        visible: opacity > 0.01
        opacity: cc.page === "" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
        transform: Translate { x: cc.page === "" ? 0 : -cc.u(24); Behavior on x { NumberAnimation { duration: Tokens.slow; easing.type: Tokens.grow } } }

      ColumnLayout {
        id: mainCol
        x: cc.wide && !cc.islandLeft ? cc.w - width : 0        // (beside it, the extras are on the side away from the island)
        y: cc.fromTop ? 0 : main.height - height
        width: cc.colW
        spacing: main.spacing

        // the header: the battery (or the date), and the ways on
        RowLayout {
            id: head
            readonly property int stopCol: -1
            Layout.fillWidth: true
            spacing: cc.u(8)
            Text {
                text: cc.hasBattery ? (cc.charging ? "battery_charging_full" : cc.charge <= 15 ? "battery_alert" : "battery_" + Math.min(6, Math.round(cc.charge / 100 * 6)) + "_bar") : "desktop_windows"
                color: cc.hasBattery && cc.charge <= 15 && !cc.charging ? cc.pal.bad : cc.pal.fgDim
                font.family: Tokens.font.icons
                font.pixelSize: cc.u(20)
            }
            Text {
                Layout.fillWidth: true
                readonly property int mins: Math.round((Number(cc.batt["Smoothed Remaining msec"]) || 0) / 60000)
                text: cc.hasBattery ? cc.charge + "%" + (cc.charging ? "  ·  charging" : mins > 0 ? "  ·  " + Math.floor(mins / 60) + " h " + (mins % 60) + " min left" : "")
                                    : Region.date(new Date(), "dddd, d MMMM")
                color: cc.pal.fg
                elide: Text.ElideRight
                font.family: Tokens.font.ui
                font.weight: Font.DemiBold
                font.pixelSize: cc.u(13)
            }
            Repeater {
                model: (cc.light ? [] : [{ glyph: "edit", tip: "Arrange", act: "arrange" }, { glyph: "content_paste", tip: "Clipboard", act: "clipboard" }])
                       .concat(!cc.light && Prefs.moduleEnabled("gamekeeper", Prefs.moduleEnabled("gamepad", true)) ? [{ glyph: "sports_esports", tip: "Game Keeper", act: "gamekeeper" }] : [])
                       .concat([{ glyph: "settings", tip: "Settings", act: "settings" }, { glyph: "power_settings_new", tip: "Power", act: "power" }])
                delegate: Rectangle {
                    id: hb
                    required property var modelData
                    implicitWidth: cc.u(34); implicitHeight: implicitWidth; radius: implicitWidth / 2
                    Timer {     // (the nested tests click them: where they sit once the sheet has settled)
                        running: Shell.debug; interval: 1200
                        onTriggered: { const q = Shell.rectOf(hb, 0, 0, hb.width, hb.height); console.warn("ATOM control button", hb.modelData.act, "at", Math.round(q.x + q.width / 2), Math.round(q.y + q.height / 2)) }
                    }
                    readonly property bool focusStop: visible
                    readonly property string stopKind: "button"
                    readonly property string stopLabel: hb.modelData.tip
                    readonly property string hint: hb.modelData.tip
                    Accessible.role: Accessible.Button
                    Accessible.name: hb.modelData.tip
                    Accessible.onPressAction: activate()
                    function activate() {
                        const a = hb.modelData.act
                        if (a === "arrange") cc.page = "arrange"
                        else if (a === "settings") { Shell.close(); cc.settings("") }
                        else Shell.open(a, cc.screenName, Shell.anchor)
                    }
                    color: C.alpha(cc.pal.fg, hm.containsMouse ? 0.13 : 0.06)
                    Behavior on color { ColorAnimation { duration: Tokens.fast } }
                    Text {
                        anchors.centerIn: parent
                        text: hb.modelData.glyph
                        color: hm.containsMouse && hb.modelData.act === "power" ? cc.pal.bad : cc.pal.fg
                        font.family: Tokens.font.icons
                        font.pixelSize: cc.u(18)
                    }
                    MouseArea {
                        id: hm
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: hb.activate()
                        onContainsMouseChanged: containsMouse ? cc.hintOn(hb) : cc.hintGone(hb)
                    }
                }
            }
        }

        // what's playing
        Rectangle {
            id: musicCard
            readonly property bool shows: !cc.light && music.present
            parent: cc.fromTop ? musicAfter : musicBefore
            width: cc.colW; height: implicitHeight
            visible: shows
            readonly property int stopCol: -1
            implicitHeight: cc.u(72)
            radius: cc.u(18)
            color: C.alpha(cc.pal.fg, 0.055)
            border.width: 1
            border.color: C.alpha(cc.pal.edge, Tokens.alpha.outline)
            Kirigami.ShadowedImage {
                id: art
                x: cc.u(10)
                anchors.verticalCenter: parent.verticalCenter
                width: cc.u(52); height: width
                radius: cc.u(12)
                color: C.alpha(cc.pal.fg, 0.08)
                source: music.artUrl
                fillMode: Image.PreserveAspectCrop
            }
            Column {
                anchors { left: art.right; leftMargin: cc.u(12); right: ctl.left; rightMargin: cc.u(8); verticalCenter: parent.verticalCenter }
                Text { width: parent.width; text: music.track; elide: Text.ElideRight; color: cc.pal.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: cc.u(13) }
                Text { width: parent.width; text: music.artist; elide: Text.ElideRight; color: cc.pal.fgDim; font.family: Tokens.font.ui; font.pixelSize: cc.u(12) }
            }
            Row {
                id: ctl
                anchors { right: parent.right; rightMargin: cc.u(10); verticalCenter: parent.verticalCenter }
                spacing: cc.u(2)
                Repeater {
                    model: [{ g: "skip_previous", a: 0 }, { g: music.playing ? "pause" : "play_arrow", a: 1 }, { g: "skip_next", a: 2 }]
                    delegate: Rectangle {
                        id: mb
                        required property var modelData
                        readonly property bool focusStop: visible
                        readonly property string stopKind: "button"
                        readonly property string stopLabel: ["Previous", "Play or pause", "Next"][mb.modelData.a]
                        Accessible.role: Accessible.Button
                        Accessible.name: stopLabel
                        Accessible.onPressAction: activate()
                        function activate() { mb.modelData.a === 0 ? music.prev() : mb.modelData.a === 1 ? music.toggle() : music.next() }
                        width: cc.u(mb.modelData.a === 1 ? 38 : 32); height: width; radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        color: mb.modelData.a === 1 ? C.alpha(cc.pal.primary, mbm.containsMouse ? 0.4 : 0.28) : C.alpha(cc.pal.fg, mbm.containsMouse ? 0.12 : 0)
                        Text { anchors.centerIn: parent; text: mb.modelData.g; color: cc.pal.fg; font.family: Tokens.font.icons; font.pixelSize: cc.u(20) }
                        MouseArea {
                            id: mbm
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mb.activate()
                        }
                    }
                }
            }
        }

        Item { id: musicBefore; visible: musicCard.shows && !cc.fromTop; Layout.fillWidth: true; implicitHeight: musicCard.implicitHeight }
        Item { id: beforeMosaic; visible: extras.any && !cc.wide && !cc.fromTop; Layout.fillWidth: true; implicitHeight: extras.implicitHeight }

        // the mosaic: what you came for, always in the same places
        RowLayout {
            id: mosaic
            Layout.fillWidth: true
            spacing: cc.u(8)
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: cc.u(8)
                ColumnLayout {
                    readonly property int stopCol: 0
                    Layout.fillWidth: true
                    visible: cc.wears("wifi") || cc.wears("bt")
                    spacing: cc.u(8)
                    Tile {
                        id: wifiTile
                        visible: cc.wears("wifi")
                        Layout.fillWidth: true
                        pal: cc.pal; ui: cc.ui
                        icon: radios.wirelessEnabled && cards.wirelessDeviceAvailable ? "wifi" : "wifi_off"
                        label: "Wi-Fi"
                        sub: !cards.wirelessDeviceAvailable ? "No Wi-Fi card" : !radios.wirelessEnabled ? "Off" : cc.netName || "Not connected"
                        on: radios.wirelessEnabled && cards.wirelessDeviceAvailable
                        more: true
                        onToggled: if (cards.wirelessDeviceAvailable) cc.radio("wifi", () => nmHandler.enableWireless(!radios.wirelessEnabled)); else opened()
                        onOpened: cc.page = "wifi"
                    }
                    Tile {
                        id: btTile
                        visible: cc.wears("bt")
                        Layout.fillWidth: true
                        pal: cc.pal; ui: cc.ui
                        icon: btPage.on ? (btPage.connected ? "bluetooth_connected" : "bluetooth") : "bluetooth_disabled"
                        label: "Bluetooth"
                        sub: btPage.on ? btPage.summary : "Off"
                        on: btPage.on
                        more: true
                        onToggled: cc.setBt(!btPage.on)
                        onOpened: cc.page = "bt"
                    }
                }
                Rectangle {     // the other switches
                    readonly property int stopCol: 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: cc.rounds.length > 0
                    implicitHeight: circles.implicitHeight + 2 * cc.u(13)
                    radius: cc.u(18)
                    color: C.alpha(cc.pal.fg, cc.pal.light ? 0.05 : 0.035)
                    border.width: 1
                    border.color: C.alpha(cc.pal.edge, Tokens.alpha.outline)
                    GridLayout {
                        id: circles
                        anchors { left: parent.left; right: parent.right; margins: cc.u(6); verticalCenter: parent.verticalCenter }
                        columns: 3
                        uniformCellWidths: true
                        rowSpacing: cc.u(11)
                        columnSpacing: cc.u(2)
                        Repeater {
                            model: cc.rounds
                            Round {
                                required property string modelData
                                readonly property var s: cc.sw[modelData] || ({})
                                Layout.fillWidth: true
                                pal: cc.pal; ui: cc.ui
                                icon: s.icon || ""
                                label: s.label || ""
                                on: s.on === true
                                more: s.more === true
                                busy: s.busy === true
                                onToggled: s.press()
                                onOpened: if (s.open) s.open()
                            }
                        }
                    }
                }
            }
            ColumnLayout {      // this screen's brightness
                id: brightCol
                readonly property int stopCol: 1
                visible: screens.usable
                Layout.fillHeight: true
                Layout.preferredWidth: cc.u(70); Layout.maximumWidth: cc.u(70)
                spacing: cc.u(8)
                Pillar {
                    id: brightPillar
                    Layout.fillWidth: true; Layout.fillHeight: true
                    pal: cc.pal; ui: cc.ui
                    name: "Brightness"
                    level: screens.mine
                    icon: "brightness_6"
                    grabbed: cc.grabbed === brightPillar
                    onHoveredChanged: hovered ? cc.hintOn(brightPillar) : cc.hintGone(brightPillar)
                }
                Push {
                    visible: !cc.light && screens.count > 1
                    Layout.fillWidth: true
                    small: true
                    pal: cc.pal; ui: cc.ui
                    text: "Screens"
                    onClicked: cc.page = "screens"
                }
            }
            ColumnLayout {      // the volume
                readonly property int stopCol: 2
                Layout.fillHeight: true
                Layout.preferredWidth: cc.u(70); Layout.maximumWidth: cc.u(70)
                spacing: cc.u(8)
                Pillar {
                    id: volPillar
                    Layout.fillWidth: true; Layout.fillHeight: true
                    pal: cc.pal; ui: cc.ui
                    name: "Volume"
                    level: sound.sink ? sound.output : null
                    icon: sound.volIcon(sound.sink)
                    none: "No output device"
                    grabbed: cc.grabbed === volPillar
                    onHoveredChanged: hovered ? cc.hintOn(volPillar) : cc.hintGone(volPillar)
                }
                Push {
                    visible: !cc.light
                    Layout.fillWidth: true
                    small: true
                    pal: cc.pal; ui: cc.ui
                    text: "Devices"
                    onClicked: cc.page = "audio"
                }
            }
        }

        Item { id: musicAfter; visible: musicCard.shows && cc.fromTop; Layout.fillWidth: true; implicitHeight: musicCard.implicitHeight }
        Item { id: afterMosaic; visible: extras.any && !cc.wide && cc.fromTop; Layout.fillWidth: true; implicitHeight: extras.implicitHeight }

        // the light one's way on: the same sheet grows into the whole control center
        Rectangle {
            id: all
            readonly property int stopCol: -1
            visible: cc.light
            readonly property bool focusStop: visible
            readonly property string stopKind: "button"
            readonly property string stopLabel: "All controls"
            Accessible.role: Accessible.Button
            Accessible.name: stopLabel
            Accessible.onPressAction: activate()
            function activate() { cc.openAll() }
            Layout.fillWidth: true
            implicitHeight: cc.u(38)
            radius: height / 2
            color: C.alpha(cc.pal.fg, allM.pressed ? 0.13 : allM.containsMouse ? 0.1 : 0.05)
            Behavior on color { ColorAnimation { duration: Tokens.fast } }
            Row {
                anchors.centerIn: parent
                spacing: cc.u(6)
                Text { anchors.verticalCenter: parent.verticalCenter; text: "All controls"; color: cc.pal.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: cc.u(12) }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "open_in_full"; color: cc.pal.fgDim; font.family: Tokens.font.icons; font.pixelSize: cc.u(15) }
            }
            MouseArea { id: allM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: all.activate() }
            Timer {     // (the nested tests click it: where it sits once the sheet has settled)
                running: Shell.debug && cc.light; interval: 1200
                onTriggered: { const q = Shell.rectOf(all, 0, 0, all.width, all.height); console.warn("ATOM control button all at", Math.round(q.x + q.width / 2), Math.round(q.y + q.height / 2)) }
            }
        }
      }

      // the extras: only while there's something (in their place in the column, or beside it)
      ColumnLayout {
        id: extras
        readonly property bool any: !cc.light && (sound.busy || room.present)
        parent: cc.wide ? main : cc.fromTop ? afterMosaic : beforeMosaic
        visible: any
        x: cc.wide && cc.islandLeft ? cc.w - width : 0
        y: cc.wide && !cc.fromTop ? main.height - height : 0
        width: cc.colW
        spacing: cc.u(12)

        // the apps' volumes, and the microphone while someone listens
        Sound {
            id: sound
            readonly property int stopCol: -1
            visible: busy
            Layout.fillWidth: true
            pal: cc.pal; ui: cc.ui
            dry: Shell.debug
            focusItem: cc.focusItem
        }

        // the room's lights (when local drivers answer): levels here, everything else on the Room panel
        Card {
            Layout.fillWidth: true
            visible: room.present
            readonly property int stopCol: -1
            pal: cc.pal; ui: cc.ui
            title: room.roomTitle
            action: "Colours & more"
            actionIcon: "palette"
            onActionClicked: cc.openRoom()
            Level {
                id: lampLvl
                Layout.fillWidth: true
                visible: room.lampReachable
                pal: cc.pal; ui: cc.ui
                focused: cc.focusItem === lampLvl
                icon: room.lampOn ? room.lampIcon : room.lampOffIcon
                label: room.lampLabel
                sub: room.lampOn ? "" : "off"
                value: room.lampBright / 100
                dim: !room.lampOn
                onMoved: v => cc.act("lamp " + Math.round(v * 100), () => room.setLampBright(v * 100))
                onIconClicked: cc.act("lamp", () => room.setLamp(!room.lampOn))
            }
            Level {
                id: screenLvl
                Layout.fillWidth: true
                visible: room.screenEnabled
                pal: cc.pal; ui: cc.ui
                focused: cc.focusItem === screenLvl
                icon: room.screenTrouble ? "bluetooth_disabled" : room.displayIcon
                label: room.displayLabel
                sub: room.screenTrouble ? "can't reach it" : room.screenOn ? room.screenShowing : "off"
                value: room.screenBright / 100
                dim: !room.screenOn || room.screenTrouble
                onMoved: v => cc.act("room screen " + Math.round(v * 100), () => room.setScreenBright(v * 100))
                onIconClicked: cc.act("room screen", () => room.setScreen(!room.screenOn))
            }
            Level {
                id: stripLvl
                Layout.fillWidth: true
                visible: room.stripEnabled
                pal: cc.pal; ui: cc.ui
                focused: cc.focusItem === stripLvl
                icon: room.stripTrouble ? "bluetooth_disabled" : room.stripIcon
                label: room.stripLabel
                sub: room.stripTrouble ? "can't reach it" : room.stripOn ? "" : "off"
                value: room.stripBright / 100
                dim: !room.stripOn || room.stripTrouble
                onMoved: v => cc.act("strip " + Math.round(v * 100), () => room.setStripBright(v * 100))
                onIconClicked: cc.act("strip", () => room.setStrip(!room.stripOn))
            }
            Repeater {      // the hub's extra lights (by id: the key changes only when the set does)
                model: room.present ? cc.roomExtraIds : []
                Level {
                    id: xl
                    required property string modelData
                    readonly property var l: room.extraLights.find(x => x.id === modelData) || ({ label: "", icon: "", offIcon: "", on: false, wantOn: false, bright: 0, unplugged: false, trouble: false, summary: "" })
                    Layout.fillWidth: true
                    pal: cc.pal; ui: cc.ui
                    focused: cc.focusItem === xl
                    icon: l.unplugged ? "usb_off" : l.on ? l.icon : l.offIcon
                    label: l.label
                    sub: l.unplugged || l.trouble ? l.summary.toLowerCase() : l.on ? "" : "off"
                    value: l.bright / 100
                    dim: !l.on
                    onMoved: v => cc.act("light " + modelData + " " + Math.round(v * 100), () => room.setLightBright(modelData, v * 100))
                    onIconClicked: if (!l.unplugged) cc.act("light " + modelData, () => room.setLight(modelData, { on: !l.wantOn }))
                }
            }
        }

      }

    }
    }

    // ------------------------------------------------------------------ the pages
    function setBt(on) {
        act("bluetooth " + (on ? "on" : "off"), () => {
            bt.bluetoothBlocked = !on
            for (const a of Array.prototype.slice.call(bt.adapters || [])) a.powered = on      // (one switched off on its own)
        })
    }
    ColumnLayout {
        id: pageCol
        // what it shows: a page on its way out keeps its rows until it's gone
        property string at: ""
        Connections { target: cc; function onPageChanged() { if (cc.page !== "") pageCol.at = cc.page } }
        onVisibleChanged: if (!visible && cc.page === "") at = ""
        readonly property var titles: ({ wifi: "Wi-Fi", bt: "Bluetooth", dnd: "Do Not Disturb", vpn: "VPN", screens: "Screens", audio: "Sound devices", hdr: "HDR", arrange: "Arrange" })
        readonly property var kcms: ({ wifi: "kcm_networkmanagement", bt: "kcm_bluetooth", dnd: "kcm_notifications", vpn: "kcm_networkmanagement", screens: "kcm_kscreen", audio: "kcm_pulseaudio", hdr: "kcm_kscreen" })
        readonly property real fullHeight: pageHead.implicitHeight + spacing + pageBody.implicitHeight
        x: Math.round((cc.width - width) / 2)
        width: cc.u(430)
        height: cc.height
        spacing: cc.u(10)
        visible: opacity > 0.01
        opacity: cc.page !== "" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
        transform: Translate { x: cc.page !== "" ? 0 : cc.u(24); Behavior on x { NumberAnimation { duration: Tokens.slow; easing.type: Tokens.grow } } }

        RowLayout {
            id: pageHead
            Layout.fillWidth: true
            spacing: cc.u(8)
            Rectangle {
                id: backBtn
                readonly property bool focusStop: visible
                readonly property string stopKind: "button"
                readonly property string stopLabel: "Back"
                Accessible.role: Accessible.Button
                Accessible.name: stopLabel
                Accessible.onPressAction: activate()
                function activate() { cc.back() }
                implicitWidth: cc.u(34); implicitHeight: implicitWidth; radius: implicitWidth / 2
                color: C.alpha(cc.pal.fg, backM.containsMouse ? 0.13 : 0.06)
                Text { anchors.centerIn: parent; text: "arrow_back"; color: cc.pal.fg; font.family: Tokens.font.icons; font.pixelSize: cc.u(18) }
                MouseArea { id: backM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cc.back() }
            }
            Text {
                Layout.fillWidth: true
                text: pageCol.titles[pageCol.at] || ""
                color: cc.pal.fg
                font.family: Tokens.font.display
                font.weight: Font.DemiBold
                font.pixelSize: cc.u(18)
            }
            Rectangle {     // more settings for this page
                id: moreBtn
                visible: !!pageCol.kcms[pageCol.at]
                readonly property bool focusStop: visible
                readonly property string stopKind: "button"
                readonly property string stopLabel: "More settings"
                readonly property string hint: "More settings"
                Accessible.role: Accessible.Button
                Accessible.name: stopLabel
                Accessible.onPressAction: activate()
                function activate() { Shell.close(); cc.settings(pageCol.kcms[pageCol.at]) }
                implicitWidth: cc.u(34); implicitHeight: implicitWidth; radius: implicitWidth / 2
                color: C.alpha(cc.pal.fg, kcmM.containsMouse ? 0.13 : 0.06)
                Text { anchors.centerIn: parent; text: "tune"; color: cc.pal.fg; font.family: Tokens.font.icons; font.pixelSize: cc.u(18) }
                MouseArea {
                    id: kcmM
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: parent.activate()
                    onContainsMouseChanged: containsMouse ? cc.hintOn(moreBtn) : cc.hintGone(moreBtn)
                }
            }
        }

      Flickable {
        id: pageView
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentWidth: width
        contentHeight: pageBody.implicitHeight
        interactive: contentHeight > height + 1
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds
        Connections { target: pageCol; function onAtChanged() { pageView.contentY = 0 } }
       ColumnLayout {
        id: pageBody
        width: pageView.width
        spacing: cc.u(8)

        Networks {
            visible: pageCol.at === "wifi"
            Layout.fillWidth: true
            pal: cc.pal; ui: cc.ui
            source: nets
            showing: pageCol.at === "wifi"
            radio: radios.wirelessEnabled
            device: cards.wirelessDeviceAvailable
            act: cc.radio
            log: Shell.debug
            onMore: { Shell.close(); cc.settings("kcm_networkmanagement") }
            onTurnOn: cc.radio("wifi", () => nmHandler.enableWireless(true))
            onLeave: event => { cc.takeKeys(); cc.keyed = true; cc.press(event.key) }
            onDone: cc.takeKeys()
        }
        Devices {
            id: btPage
            visible: pageCol.at === "bt"
            Layout.fillWidth: true
            pal: cc.pal; ui: cc.ui
            showing: pageCol.at === "bt" && cc.visible
            act: cc.radio
            log: Shell.debug
            onTurnOn: cc.setBt(true)
        }
        // Do Not Disturb: until when
        Repeater {
            model: pageCol.at === "dnd" ? Quiet.options(new Date()).concat(cc.dnd ? [{ id: "off", title: "Turn it off", until: null }] : []) : []
            delegate: PanelRow {
                required property var modelData
                pal: cc.pal; ui: cc.ui
                glyph: ({ hour: "timelapse", evening: "wb_twilight", morning: "bedtime", forever: "do_not_disturb_on", off: "notifications" })[modelData.id]
                title: modelData.title
                sub: modelData.id === "hour" || modelData.id === "morning" || modelData.id === "evening" ? "Until " + cc.clock(modelData.until) : ""
                quiet: modelData.id === "off"
                onClicked: { cc.act("dnd " + modelData.id, () => cc.setDnd(modelData.until)); cc.back() }
            }
        }
        Repeater {
            model: pageCol.at === "vpn" ? cc.vpns.map(v => v.path) : []
            delegate: PanelRow {
                required property string modelData
                readonly property var v: cc.vpns.find(x => x.path === modelData) || ({ name: "", on: false, busy: false })
                pal: cc.pal; ui: cc.ui
                glyph: "vpn_key"
                title: v.name
                sub: v.on ? "Connected" : v.busy ? "Connecting…" : "Not connected"
                on: v.on
                onClicked: cc.flipVpn(v)
            }
        }
        // every screen's brightness (this screen's is the main page's tall slider too)
        Screens {
            id: screens
            visible: pageCol.at === "screens"
            Layout.fillWidth: true
            pal: cc.pal; ui: cc.ui
            screenName: cc.screenName
            dry: Shell.debug
            focusItem: cc.focusItem
        }
        Arrange {
            visible: pageCol.at === "arrange"
            Layout.fillWidth: true
            pal: cc.pal; ui: cc.ui
            items: cc.arrangeItems
            grabbed: cc.grabbed
            keyed: cc.keyed
            onOrder: ids => cc.arrange({ order: ids })
            onShow: (id, on) => cc.arrange({ hidden: Order.toggle(cc.arranged.hidden, id, on) })
            onReset: cc.arrange({ order: [], hidden: [] })
        }

        // HDR: one row per HDR-capable enabled screen (this screen first); a click switches that screen
        Repeater {
            model: pageCol.at === "hdr" ? cc.hdrConnectors : []
            delegate: PanelRow {
                required property string modelData
                readonly property var scr: cc.hdrScreens.find(s => s.connector === modelData)
                    || ({ connector: modelData, name: modelData, label: "", internal: false, tv: false, hdr: false, here: false })
                pal: cc.pal; ui: cc.ui
                glyph: scr.internal ? "laptop" : scr.tv ? "tv" : "monitor"
                title: scr.name || scr.label || scr.connector
                sub: Hdr.rowSub(scr)
                on: scr.hdr
                onClicked: cc.setHdr([scr.connector], !scr.hdr)
            }
        }
        Text {
            visible: pageCol.at === "hdr" && cc.hdrScreens.length === 0
            text: "No HDR-capable screens"
            color: cc.pal.fgSmall
            font.family: Tokens.font.ui
            font.pixelSize: cc.u(13)
        }

        // sound devices: pick where it plays, then where it listens
        Caption { visible: pageCol.at === "audio"; pal: cc.pal; ui: cc.ui; text: "Output" }
        Repeater {
            model: pageCol.at === "audio" ? sinks : null
            delegate: PanelRow {
                required property var model
                readonly property var po: model.PulseObject
                readonly property bool real: !!po && po.name !== "auto_null"
                visible: real
                Layout.preferredHeight: real ? implicitHeight : 0
                pal: cc.pal; ui: cc.ui
                glyph: sound.formIcon(po)
                title: sound.devName(po)
                sub: po && po.default ? "Playing here" : sound.portName(po)
                on: !!po && po.default
                onClicked: if (po) cc.act("output " + po.name, () => po.default = true)
            }
        }
        Caption { visible: pageCol.at === "audio"; pal: cc.pal; ui: cc.ui; text: "Input" }
        Repeater {
            model: pageCol.at === "audio" ? sources : null
            delegate: PanelRow {
                required property var model
                readonly property var po: model.PulseObject
                // (a monitor is an output's copy, not a microphone)
                readonly property bool real: !!po && po.name !== "auto_null" && !/\.monitor$/.test(po.name)
                                             && String((po.properties || {})["device.class"] || "") !== "monitor"
                visible: real
                Layout.preferredHeight: real ? implicitHeight : 0
                pal: cc.pal; ui: cc.ui
                glyph: "mic"
                title: sound.devName(po)
                sub: po && po.default ? "Listening here" : sound.portName(po)
                on: !!po && po.default
                onClicked: if (po) cc.act("input " + po.name, () => po.default = true)
            }
        }
        Level {     // (its own level: on the main page only while something listens)
            id: micLvl
            visible: pageCol.at === "audio" && !!sound.source
            Layout.fillWidth: true
            pal: cc.pal; ui: cc.ui
            focused: cc.focusItem === micLvl
            icon: !sound.source || sound.source.muted ? "mic_off" : "mic"
            label: "Microphone level"
            sub: sound.source && sound.source.muted ? "muted" : ""
            value: sound.source ? sound.source.volume / sound.normal : 0
            max: sound.maxVol; step: sound.step
            dim: !!sound.source && sound.source.muted
            writable: !!sound.source && sound.source.volumeWritable !== false
            onMoved: v => sound.setVol(sound.source, v)
            onIconClicked: if (sound.source) sound.setMute(sound.source, !sound.source.muted)
        }
       }
      }
        Vol.SinkModel { id: sinks }
        Vol.SourceModel { id: sources }
    }

    // the name of a button that is only an icon
    Rectangle {
        id: tip
        property bool up: false
        property string text: ""
        z: 5
        function show(it) {
            const r = cc.boxOf(it)
            text = String(it.hint || it.stopLabel || "")
            if (!text) return
            const w = tipText.implicitWidth + 2 * cc.u(10), h = tipText.implicitHeight + 2 * cc.u(5)
            x = Math.round(Math.max(0, Math.min(cc.width - w, r.x + r.width / 2 - w / 2)))
            y = Math.round(it.stopKind !== "pillar" && r.y + r.height + cc.u(6) + h <= cc.height ? r.y + r.height + cc.u(6) : Math.max(0, r.y - h - cc.u(6)))
            up = true
            if (Shell.debug) console.warn("ATOM control hint", JSON.stringify(text))
        }
        width: tipText.implicitWidth + 2 * cc.u(10); height: tipText.implicitHeight + 2 * cc.u(5)
        radius: cc.u(9)
        color: cc.pal.surfaceHighest
        border.width: 1
        border.color: C.alpha(cc.pal.edge, 0.16)
        visible: opacity > 0.01
        opacity: up ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.fast } }
        Text { id: tipText; anchors.centerIn: parent; text: tip.text; color: cc.pal.fg; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: cc.u(12) }
    }

    SelectorLayer {             // the focus ring, over everything
        selector: sel
        anchors.fill: parent
        visible: cc.keyed && !!cc.focusItem
        part: "ring"
        ink: cc.pal.fg; line: cc.u(2)
    }
}
