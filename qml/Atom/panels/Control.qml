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

// The control center (the status island's panel), in two columns of groups:
//   left:  the header (battery or date, Game Keeper, settings, power), the quick toggles (Wi-Fi, Bluetooth, Do Not
//          Disturb, night light, the power profile, the battery saver, TV focus, HDR, modules' own), then the screens'
//          brightness (parts/Screens.qml: this screen first);
//   right: what's playing, the sound (parts/Sound.qml: the output and the apps on it, one row per app with its
//          streams named by what they play, then the input), the room's lights when home (their pill: the Room
//          panel).
// The light one (kind "quick": Quick settings, or the status island's own setting) is one column of the same: four
// switches, this screen's brightness, the output's volume, and "All controls", which grows it into the whole.
// Wi-Fi, Bluetooth, HDR (when several HDR-capable screens are lit) and the sound devices open their own page in place
// (the sheet reshapes around it, as narrow as
// the page's column: no empty glass either side; the main page, a full width, slides out clipped). Esc steps
// back, then closes. Under Shell.debug (the nested tests) nothing applies: radios, toggles, volumes and
// brightness only log ("ATOM control run ...", "ATOM control volume ..."): they are the user's REAL ones.
FocusScope {
    id: cc
    property RicePalette ricePalette: null
    property string screenName: ""
    property real ui: 1
    property string kind: ""
    property var args: ({})
    readonly property RicePalette pal: ricePalette
    function u(n) { return Math.round(n * ui) }

    readonly property real colW: u(370)
    readonly property bool light: kind === "quick"
    readonly property real w: light ? colW : 2 * colW + u(24)
    property string page: ""                    // "" (main), "wifi", "bt", "audio", "hdr"
    implicitWidth: page === "" ? w : pageCol.width
    implicitHeight: page === "" ? main.implicitHeight : pageCol.implicitHeight
    Behavior on implicitHeight { enabled: false }

    function enter() { page = ""; keyed = false; focusItem = null; night.read(); if (!light) { room.refresh(); tvProbe(); hdrProbe() } forceActiveFocus() }
    function back() { page = "" }

    // ------------------------------------------------------------------ the keys (and a game pad: D-pad, A, B, X, LB/RB)
    // The focus walks the panel's stops: every shown item with `focusStop` (the tiles, the levels, the cards' pills,
    // the round buttons, the pages' rows), each with activate() (Enter, Space, the pad's A: a toggle, a mute, a
    // button), maybe menu() (the Menu key, the pad's X: a tile's page, an app's streams) and, a level, stepBy()
    // (Left/Right). Up/Down go to the nearest stop that way in the same column; Left/Right too, across the columns,
    // unless a level has the focus (it steps instead); Tab and Ctrl+Tab (the pad's RB) go to the next group,
    // Shift+Tab (LB) back. The first key only shows where the focus is. The ring is Rice's Selector (the user's style)
    // and shows only while the keys are in use: the pointer moving hides it. Esc steps back from a page (the focus
    // returns to what opened it), then closes.
    property Item focusItem: null
    property bool keyed: false
    property Item opener: null
    onPageChanged: {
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
    // the column (main page: 0 left, 1 right) and the group (a block of its column) a stop is in
    function placeOf(it) {
        let c = it
        while (c.parent && c.parent !== cc.stopRoot && c.parent.parent !== cc.stopRoot) c = c.parent
        if (cc.page !== "") return { col: 0, group: c.parent === cc.stopRoot ? cc.stopRoot : c }     // (a page's rows: one group)
        return { col: !cc.light && c.parent === rightCol ? 1 : 0, group: c }
    }
    function home() {
        const ss = stopsIn(stopRoot)
        if (page === "") return ss.find(s => s.stopKind === "tile") || ss[0] || null
        return ss.find(s => s.stopKind === "row" && s.on) || ss.find(s => s.stopKind === "row") || ss[0] || null
    }
    function refocus(how) {
        if (!stopRoot.visible) return           // (a page fading in: its stops show once it does, see below)
        const ss = stopsIn(stopRoot)
        if (!focusItem || ss.indexOf(focusItem) < 0) focusItem = home()
        relens(how || "jump")
    }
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
    Keys.onPressed: event => {
        const k = event.key
        if (k === Qt.Key_Escape) {
            if (page) { back(); event.accepted = true } else event.accepted = false
            return
        }
        const known = [Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right, Qt.Key_Tab, Qt.Key_Backtab,
                       Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space, Qt.Key_Menu].indexOf(k) >= 0
        if (!known) return
        event.accepted = true
        const ss = stopsIn(stopRoot)
        if (!keyed || !focusItem || ss.indexOf(focusItem) < 0) {
            // the first key shows where the focus is (Tab already goes on)
            if (!focusItem || ss.indexOf(focusItem) < 0) focusItem = home()
            const was = keyed
            keyed = true                // (the ring shows: onKeyedChanged)
            if (was) relens("appear")
            if (k !== Qt.Key_Tab && k !== Qt.Key_Backtab) return
        }
        const f = focusItem
        if (!f) return
        const steps = f.stopKind === "level" && f.writable !== false
        if (k === Qt.Key_Up) go(neighbour(f, 0, -1))
        else if (k === Qt.Key_Down) go(neighbour(f, 0, 1))
        else if (k === Qt.Key_Left) { if (steps) f.stepBy(-1); else go(neighbour(f, -1, 0)) }
        else if (k === Qt.Key_Right) { if (steps) f.stepBy(1); else go(neighbour(f, 1, 0)) }
        else if (k === Qt.Key_Tab) go(nextGroup(1))
        else if (k === Qt.Key_Backtab) go(nextGroup(-1))
        else if (k === Qt.Key_Menu) { if (f.menu) f.menu() }
        else if (f.activate) f.activate()
        relensSoon.restart()
    }
    // the pointer moving hides the ring (by its place on the screen: a still pointer under a reshaping sheet doesn't)
    HoverHandler {
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.scenePosition
            if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) > 3) { if (last.x >= 0) cc.keyed = false; last = p }
        }
    }
    onKeyedChanged: {
        if (Shell.debug) console.warn("ATOM control keys", keyed ? "on" : "off")
        relens("appear")
    }
    onFocusItemChanged: {
        if (!focusItem) { relens("jump"); return }
        if (Shell.debug) console.warn("ATOM control focus", focusItem.stopKind, JSON.stringify(String(focusItem.label || focusItem.title || focusItem.stopLabel || "")))
    }

    // the ring: on its stop, following it while the panel reshapes (rows growing in, a page)
    Selector { id: sel; style: Prefs.selectorStyle; unit: cc.u(1) }
    function relens(how) {
        const it = focusItem
        if (!keyed || !it || !it.visible) { sel.hide(); return }
        const r = boxOf(it)
        if (!(r.width > 0) || !(r.height > 0)) return
        const g = cc.u(4)
        const rad = it.radius !== undefined ? it.radius : Math.min(r.height / 2, cc.u(16))
        sel.place({ x: r.x - g, y: r.y - g, w: r.width + 2 * g, h: r.height + 2 * g, radius: rad + g }, how || "key", it, 0, true)
    }
    Timer { id: relensSoon; interval: Tokens.slow; onTriggered: cc.relens("key") }
    Connections {
        target: cc.focusItem
        ignoreUnknownSignals: true
        function onYChanged() { cc.relens("key") }
        function onHeightChanged() { cc.relens("key") }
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
    // Atom Settings at a page, through Atom's settings router (by path: the session's PATH may not have its shims)
    function settings(page) { run('"$HOME/.config/plasma-rice/bin/systemsettings"' + (page ? " " + page : ""), "settings") }

    PlasmaNM.EnabledConnections { id: radios }
    PlasmaNM.NetworkStatus { id: netStatus }
    PlasmaNM.Handler { id: nmHandler }
    readonly property string netName: {
        const s = String(netStatus.activeConnections || "")
        const line = s.split("\n").find(l => l.trim()) || ""
        return line.replace(/^.*?:\s*/, "").replace(/\s*\(.*$/, "").trim()
    }

    readonly property var bt: BluezQt.Manager
    readonly property var btDevices: Array.prototype.slice.call(bt.devices || [])     // a QML list: as an array
    readonly property var btConnected: btDevices.filter(d => d.connected)

    Batt.PowerProfilesControl { id: profiles; isSilent: true }
    readonly property var profileNames: ({ "power-saver": "Power saver", "balanced": "Balanced", "performance": "Performance" })
    readonly property var profileIcons: ({ "power-saver": "eco", "balanced": "balance", "performance": "speed" })

    NM.Settings { id: notifySettings }
    readonly property bool dnd: {
        const u = notifySettings.notificationsInhibitedUntil
        return !!u && !isNaN(u) && u > new Date()
    }
    function setDnd(on) {
        notifySettings.notificationsInhibitedUntil = on ? new Date(Date.now() + 1000 * 3600 * 24 * 365 * 10) : undefined
        if (!on) notifySettings.revokeApplicationInhibitions()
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

    // a row of a list page
    component Row2: Rectangle {
        id: r2
        property var pal
        property real ui: 1
        property string glyph: ""
        property string iconName: ""
        property string title: ""
        property string sub: ""
        property bool on: false
        signal clicked()
        readonly property bool focusStop: visible
        readonly property string stopKind: "row"
        function activate() { r2.clicked() }
        Layout.fillWidth: true
        implicitHeight: Math.round(52 * ui)
        radius: Math.round(16 * ui)
        color: on ? C.alpha(pal.primary, r2m.containsMouse ? 0.26 : 0.18) : C.alpha(pal.fg, r2m.containsMouse ? 0.09 : 0.04)
        border.width: on ? 1 : 0
        border.color: C.alpha(pal.primary, 0.5)
        Behavior on color { ColorAnimation { duration: Tokens.fast } }
        Text {
            id: r2g
            visible: r2.glyph !== ""
            x: Math.round(14 * r2.ui)
            anchors.verticalCenter: parent.verticalCenter
            text: r2.glyph
            color: r2.on ? r2.pal.primary : r2.pal.fgDim
            font.family: Tokens.font.icons
            font.pixelSize: Math.round(20 * r2.ui)
        }
        Kirigami.Icon {
            id: r2i
            visible: r2.glyph === "" && r2.iconName !== ""
            x: Math.round(12 * r2.ui)
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(24 * r2.ui); height: width
            source: r2.iconName
        }
        Column {
            anchors { left: parent.left; leftMargin: Math.round(48 * r2.ui); right: parent.right; rightMargin: Math.round(12 * r2.ui); verticalCenter: parent.verticalCenter }
            Text { width: parent.width; text: r2.title; elide: Text.ElideRight; color: r2.pal.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: Math.round(13 * r2.ui) }
            Text { width: parent.width; visible: text !== ""; text: r2.sub; elide: Text.ElideRight; color: r2.pal.muted; font.family: Tokens.font.ui; font.pixelSize: Math.round(11 * r2.ui) }
        }
        MouseArea { id: r2m; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: r2.clicked() }
    }


    // a list page's caption (Output, Input)
    component Caption: Text {
        property var pal
        property real ui: 1
        Layout.topMargin: Math.round(6 * ui)
        Layout.leftMargin: Math.round(4 * ui)
        color: pal.muted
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
    GridLayout {
        id: main
        x: Math.round((cc.width - width) / 2)       // (centred: the sheet narrows round a page as this fades out)
        width: cc.w
        columns: cc.light ? 1 : 2
        columnSpacing: cc.u(24)
        rowSpacing: cc.u(12)
        visible: opacity > 0.01
        opacity: cc.page === "" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
        transform: Translate { x: cc.page === "" ? 0 : -cc.u(24); Behavior on x { NumberAnimation { duration: Tokens.slow; easing.type: Tokens.grow } } }

      // the controls
      ColumnLayout {
        id: leftCol
        Layout.preferredWidth: cc.colW
        Layout.alignment: Qt.AlignTop
        spacing: cc.u(12)

        // the header: the battery, settings, power
        RowLayout {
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
                                    : Qt.formatDate(new Date(), "dddd, d MMMM")
                color: cc.pal.fg
                elide: Text.ElideRight
                font.family: Tokens.font.ui
                font.weight: Font.DemiBold
                font.pixelSize: cc.u(13)
            }
            Repeater {
                // (Game Keeper's panel: here until the taskbar rework gives it its own place)
                model: (!cc.light && Prefs.moduleEnabled("gamekeeper", Prefs.moduleEnabled("gamepad", true)) ? [{ glyph: "sports_esports", tip: "Game Keeper", act: "gamekeeper" }] : [])
                       .concat([{ glyph: "settings", tip: "System Settings", act: "settings" }, { glyph: "power_settings_new", tip: "Power", act: "power" }])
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
                    function activate() {
                        if (hb.modelData.act === "settings") { Shell.close(); cc.settings("") }
                        else if (hb.modelData.act === "gamekeeper") Shell.open("gamekeeper", cc.screenName, Shell.anchor)
                        else Shell.open("power", cc.screenName, Shell.anchor)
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
                    }
                }
            }
        }

        // the toggles
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            rowSpacing: cc.u(8)
            columnSpacing: cc.u(8)
            Tile {
                Layout.fillWidth: true
                pal: cc.pal; ui: cc.ui
                icon: radios.wirelessEnabled ? "wifi" : "wifi_off"
                label: "Wi-Fi"
                sub: !radios.wirelessEnabled ? "Off" : cc.netName || "On"
                on: radios.wirelessEnabled
                more: true
                onToggled: cc.act("wifi", () => nmHandler.enableWireless(!radios.wirelessEnabled))
                onOpened: { if (!Shell.debug) nmHandler.requestScan(""); cc.page = "wifi" }
            }
            Tile {
                Layout.fillWidth: true
                pal: cc.pal; ui: cc.ui
                icon: cc.bt.bluetoothOperational ? (cc.btConnected.length ? "bluetooth_connected" : "bluetooth") : "bluetooth_disabled"
                label: "Bluetooth"
                sub: !cc.bt.bluetoothOperational ? "Off" : cc.btConnected.length ? cc.btConnected.map(d => d.name).join(", ") : "On"
                on: cc.bt.bluetoothOperational
                more: true
                onToggled: cc.act("bluetooth", () => cc.bt.bluetoothBlocked = !cc.bt.bluetoothBlocked)
                onOpened: cc.page = "bt"
            }
            Tile {
                Layout.fillWidth: true
                pal: cc.pal; ui: cc.ui
                icon: cc.dnd ? "do_not_disturb_on" : "notifications"
                label: "Do Not Disturb"
                sub: cc.dnd ? "Silenced" : "Off"
                on: cc.dnd
                onToggled: cc.act("dnd", () => cc.setDnd(!cc.dnd))
            }
            Tile {
                Layout.fillWidth: true
                pal: cc.pal; ui: cc.ui
                icon: "nightlight"
                label: "Night light"
                sub: night.on ? "Warm" : "Off"
                on: night.on
                onToggled: cc.act("night", () => night.set(!night.on))
            }
            Tile {
                Layout.fillWidth: true
                visible: !cc.light && (profiles.profiles || []).length > 0
                pal: cc.pal; ui: cc.ui
                readonly property string prof: profiles.activeProfile || "balanced"
                icon: cc.profileIcons[prof] || "balance"
                label: "Power profile"
                sub: cc.profileNames[prof] || prof
                on: prof !== "balanced"
                onToggled: {       // power saver -> balanced -> performance -> power saver
                    const order = ["power-saver", "balanced", "performance"].filter(p => (profiles.profiles || []).some(x => (x.Profile || x.profile || x) === p))
                    const next = order[(order.indexOf(prof) + 1) % order.length]
                    if (next) cc.act("profile " + next, () => profiles.setProfile(next))
                }
            }
            Tile {
                Layout.fillWidth: true
                visible: !cc.light && (cc.unplugged || cc.saverOn)
                pal: cc.pal; ui: cc.ui
                icon: "eco"
                label: "Battery saver"
                sub: cc.saverOn ? "On" : "Off"
                on: cc.saverOn
                onToggled: if (cc.saverOn || cc.unplugged) cc.act("battery-saver", () => cc.run('python3 "$HOME/.config/plasma-rice/bin/battery-saver.py" ' + (cc.saverOn ? "off" : "on")))
            }
            Tile {
                Layout.fillWidth: true
                // (while on it always shows, even with the feature switched off since: the way back)
                visible: !cc.light && (cc.tvOn || (cc.tvReady && Prefs.moduleEnabled("tv_focus", true)))
                pal: cc.pal; ui: cc.ui
                icon: "tv"
                label: "TV focus"
                sub: cc.tvOn ? (cc.tvSeen && cc.tvSeen.name ? "Only " + cc.tvSeen.name : "Only the TV") : "Off"
                on: cc.tvOn
                onToggled: cc.tvFocus(!cc.tvOn)
            }
            Tile {
                Layout.fillWidth: true
                visible: !cc.light && cc.hdrScreens.length > 0
                pal: cc.pal; ui: cc.ui
                icon: cc.hdrOn ? "hdr_on" : "hdr_off"
                label: "HDR"
                sub: cc.hdrSub
                on: cc.hdrOn
                more: cc.hdrScreens.length > 1
                busy: cc.hdrBusy
                onToggled: cc.toggleHdr()
                onOpened: cc.page = "hdr"
            }
            Repeater {      // modules' own quick toggles (manifest ui.control_tile): the whole module on or off
                model: cc.light ? [] : cc.moduleTiles
                Tile {
                    id: mt
                    required property var modelData
                    readonly property bool live: Prefs.moduleEnabled(modelData.id, modelData.default)
                    // the answer shows at once; the settings file catches up when rice.py has written it
                    readonly property bool shown: cc.moduleWant[modelData.id] !== undefined ? cc.moduleWant[modelData.id] : live
                    Layout.fillWidth: true
                    pal: cc.pal; ui: cc.ui
                    icon: shown ? modelData.icon : modelData.offIcon
                    label: modelData.label
                    sub: shown ? modelData.onSub : modelData.offSub
                    on: shown
                    busy: cc.moduleWant[modelData.id] !== undefined
                    onToggled: cc.act("module " + modelData.id, () => cc.setModule(modelData.id, !shown))
                }
            }
        }

        // the screens' brightness
        Screens {
            Layout.fillWidth: true
            pal: cc.pal; ui: cc.ui
            screenName: cc.screenName
            only: cc.light
            dry: Shell.debug
            focusItem: cc.focusItem
        }
      }

      // what's going on: playing, the sound, the room
      ColumnLayout {
        id: rightCol
        Layout.preferredWidth: cc.colW
        Layout.alignment: Qt.AlignTop
        spacing: cc.u(12)

        // what's playing
        Rectangle {
            Layout.fillWidth: true
            visible: !cc.light && music.present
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

        // the sound: the output, the apps on it, the input
        Sound {
            id: sound
            Layout.fillWidth: true
            pal: cc.pal; ui: cc.ui
            only: cc.light
            dry: Shell.debug
            focusItem: cc.focusItem
            onOpenDevices: cc.page = "audio"
        }

        // the room's lights (when local drivers answer): levels here, everything else on the Room panel
        Card {
            Layout.fillWidth: true
            visible: !cc.light && room.present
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

        // the light one's way on: the same sheet grows into the whole control center
        Rectangle {
            id: all
            visible: cc.light
            readonly property bool focusStop: visible
            readonly property string stopKind: "button"
            readonly property string stopLabel: "All controls"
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
    }

    // ------------------------------------------------------------------ the pages (Wi-Fi, Bluetooth, sound devices)
    ColumnLayout {
        id: pageCol
        x: Math.round((cc.width - width) / 2)
        width: cc.colW + cc.u(60)
        spacing: cc.u(10)
        visible: opacity > 0.01
        opacity: cc.page !== "" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
        transform: Translate { x: cc.page !== "" ? 0 : cc.u(24); Behavior on x { NumberAnimation { duration: Tokens.slow; easing.type: Tokens.grow } } }

        RowLayout {
            Layout.fillWidth: true
            spacing: cc.u(8)
            Rectangle {
                id: backBtn
                readonly property bool focusStop: visible
                readonly property string stopKind: "button"
                readonly property string stopLabel: "Back"
                function activate() { cc.back() }
                implicitWidth: cc.u(34); implicitHeight: implicitWidth; radius: implicitWidth / 2
                color: C.alpha(cc.pal.fg, backM.containsMouse ? 0.13 : 0.06)
                Text { anchors.centerIn: parent; text: "arrow_back"; color: cc.pal.fg; font.family: Tokens.font.icons; font.pixelSize: cc.u(18) }
                MouseArea { id: backM; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: cc.back() }
            }
            Text {
                Layout.fillWidth: true
                text: cc.page === "wifi" ? "Wi-Fi" : cc.page === "bt" ? "Bluetooth" : cc.page === "hdr" ? "HDR" : "Sound devices"
                color: cc.pal.fg
                font.family: Tokens.font.display
                font.weight: Font.DemiBold
                font.pixelSize: cc.u(18)
            }
            Rectangle {     // more settings for this page
                readonly property bool focusStop: visible
                readonly property string stopKind: "button"
                readonly property string stopLabel: "More settings"
                function activate() { Shell.close(); cc.settings(cc.page === "wifi" ? "kcm_networkmanagement" : cc.page === "bt" ? "kcm_bluetooth" : cc.page === "hdr" ? "kcm_kscreen" : "kcm_pulseaudio") }
                implicitWidth: cc.u(34); implicitHeight: implicitWidth; radius: implicitWidth / 2
                color: C.alpha(cc.pal.fg, kcmM.containsMouse ? 0.13 : 0.06)
                Text { anchors.centerIn: parent; text: "tune"; color: cc.pal.fg; font.family: Tokens.font.icons; font.pixelSize: cc.u(18) }
                MouseArea {
                    id: kcmM
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: parent.activate()
                }
            }
        }

        // Wi-Fi: the networks around, the known ones connect with a click (others: System Settings)
        PlasmaNM.NetworkModel { id: nets }
        PlasmaNM.AppletProxyModel { id: netList; sourceModel: cc.page === "wifi" ? nets : null }
        Repeater {
            model: cc.page === "wifi" ? netList : null
            delegate: Row2 {
                required property var model
                readonly property bool wifi: model.Type === PlasmaNM.Enums.Wireless
                readonly property bool active: model.ConnectionState === PlasmaNM.Enums.Activated
                readonly property bool busy: model.ConnectionState === PlasmaNM.Enums.Activating
                visible: wifi
                Layout.preferredHeight: wifi ? implicitHeight : 0
                pal: cc.pal; ui: cc.ui
                glyph: model.Signal > 70 ? "signal_wifi_4_bar" : model.Signal > 45 ? "network_wifi_3_bar" : model.Signal > 20 ? "network_wifi_2_bar" : "network_wifi_1_bar"
                title: model.ItemUniqueName || model.Name
                sub: active ? "Connected" : busy ? "Connecting…" : model.ConnectionPath ? "Saved" : (model.SecurityType > 0 ? "Secured" : "Open")
                on: active
                onClicked: {
                    if (active) cc.act("wifi off " + model.Name, () => nmHandler.deactivateConnection(model.ConnectionPath, model.DevicePath))
                    else if (model.ConnectionPath) cc.act("wifi on " + model.Name, () => nmHandler.activateConnection(model.ConnectionPath, model.DevicePath, model.SpecificPath))
                    else { Shell.close(); cc.settings("kcm_networkmanagement") }
                }
            }
        }

        // Bluetooth: the paired devices, a click connects or disconnects
        Repeater {
            model: cc.page === "bt" ? cc.btDevices.filter(d => d.paired) : []
            delegate: Row2 {
                required property var modelData
                pal: cc.pal; ui: cc.ui
                iconName: modelData.icon || "bluetooth"
                title: modelData.name
                sub: modelData.connected ? "Connected" + (modelData.battery ? "  ·  " + modelData.battery.percentage + "%" : "") : "Not connected"
                on: modelData.connected
                onClicked: cc.act("bt " + modelData.name, () => modelData.connected ? modelData.disconnectFromDevice() : modelData.connectToDevice())
            }
        }
        Text {
            visible: cc.page === "bt" && !cc.bt.bluetoothOperational
            text: "Bluetooth is off"
            color: cc.pal.muted
            font.family: Tokens.font.ui
            font.pixelSize: cc.u(13)
        }

        // HDR: one row per HDR-capable enabled screen (this screen first); a click switches that screen
        Repeater {
            model: cc.page === "hdr" ? cc.hdrConnectors : []
            delegate: Row2 {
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
            visible: cc.page === "hdr" && cc.hdrScreens.length === 0
            text: "No HDR-capable screens"
            color: cc.pal.muted
            font.family: Tokens.font.ui
            font.pixelSize: cc.u(13)
        }

        // sound devices: pick where it plays, then where it listens
        Caption { visible: cc.page === "audio"; pal: cc.pal; ui: cc.ui; text: "Output" }
        Repeater {
            model: cc.page === "audio" ? sinks : null
            delegate: Row2 {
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
        Caption { visible: cc.page === "audio"; pal: cc.pal; ui: cc.ui; text: "Input" }
        Repeater {
            model: cc.page === "audio" ? sources : null
            delegate: Row2 {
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
        Vol.SinkModel { id: sinks }
        Vol.SourceModel { id: sources }
    }

    SelectorLayer {             // the focus ring, over everything
        selector: sel
        anchors.fill: parent
        visible: cc.keyed && !!cc.focusItem
        part: "ring"
        ink: cc.pal.fg; line: cc.u(2)
    }
}
