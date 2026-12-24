import QtQuick
import QtQuick.Layouts
import org.kde.plasma.networkmanagement as PlasmaNM
import org.kde.plasma.workspace.dbus as DBus
import Rice

// The control center's Wi-Fi page: the networks around, the one in use first. A press connects (a known one, an open one) or
// disconnects; one that needs a password asks for it in its own row, and again, saying so, when it was wrong. A company network
// (a user name, a certificate) goes to KDE's page (`more`). The last row joins a network that hides its name.
//
// Plasma's model moves its rows by swapping what's in them, so this page keeps its own, by name: a row being typed in or
// focused stays that network's, and the list holds still while a password is typed.
//
// A network joined here is saved by NetworkManager as it's tried; one that didn't connect is forgotten again, so the next
// press asks afresh. `act(what, fn)`: how the panel runs things (tests only log it).
ColumnLayout {
    id: np
    required property RicePalette pal
    property real ui: 1
    property var source: null               // a PlasmaNM.NetworkModel (the panel's)
    property bool showing: false            // the page is up: it searches, and looks again now and then
    property bool radio: true               // the Wi-Fi switch
    property bool device: true              // there's a Wi-Fi card
    property var act: (what, fn) => fn()
    property bool log: false                // (tests)
    signal more()
    signal turnOn()
    signal leave(var event)                 // a field gives the keys back
    signal done()
    function u(n) { return Math.round(n * ui) }
    spacing: u(8)

    property string asking: ""              // the network whose password is asked for ("hidden": the last row)
    property string typed: ""               // (here, not in the row: the list moves its rows as networks come and go)
    property string typedName: ""
    property var trying: null               // { id, made, seen, path, dev }: the one being joined (made: here, just now)
    property var failed: ({})               // id -> what went wrong

    PlasmaNM.Handler {
        id: handler
        onConnectionActivationFailed: (path, message) => { if (np.trying && np.trying.path === path) np.fail("") }
    }
    PlasmaNM.AppletProxyModel { id: list; sourceModel: np.showing ? np.source : null }
    Instantiator {
        id: probes
        model: list
        delegate: QtObject {
            required property var model
            readonly property string key: model.Type !== PlasmaNM.Enums.Wireless ? "" : JSON.stringify({ name: String(model.Ssid || model.Name), st: model.ConnectionState,
                path: String(model.ConnectionPath || ""), dev: String(model.DevicePath || ""), spec: String(model.SpecificPath || ""), sec: model.SecurityType,
                signal: model.Signal })
            onKeyChanged: np.resync()
        }
        onObjectAdded: np.resync()
        onObjectRemoved: np.resync()
    }
    property var info: ({})                 // id -> what its row says (the probe's key)
    ListModel { id: rowsModel }             // { nid }, changed in place
    property bool queued: false
    function resync() { if (!queued) { queued = true; Qt.callLater(sync) } }
    function sync() {
        queued = false
        const S = PlasmaNM.Enums, inf = {}, ids = []
        const weight = r => r.st === S.Activated ? 4 : r.st === S.Activating ? 3 : r.path !== "" ? 2 : 1
        for (let i = 0; i < probes.count; i++) {
            const o = probes.objectAt(i)
            if (!o || o.key === "") continue
            const r = JSON.parse(o.key)
            r.id = r.name + "|" + r.dev
            // (one being saved is there twice for a moment: the network, and its connection)
            if (inf[r.id]) { if (weight(r) > weight(inf[r.id])) inf[r.id] = r; continue }
            inf[r.id] = r
            ids.push(r.id)
        }
        info = inf
        if (asking !== "") {
            const was = []
            for (let i = 0; i < rowsModel.count; i++) was.push(rowsModel.get(i).nid)
            const at = id => { const i = was.indexOf(id); return i < 0 ? 1000 : i }
            ids.sort((p, q) => at(p) - at(q))
        }
        for (let i = rowsModel.count - 1; i >= 0; i--) if (!inf[rowsModel.get(i).nid]) rowsModel.remove(i)
        for (let i = 0; i < ids.length; i++) {
            let j = -1
            for (let k = i; k < rowsModel.count; k++) if (rowsModel.get(k).nid === ids[i]) { j = k; break }
            if (j < 0) rowsModel.insert(i, { nid: ids[i] })
            else if (j !== i) rowsModel.move(j, i, 1)
        }
        for (const id of ids) saw(inf[id])
    }
    onAskingChanged: if (asking === "") resync()
    function scan() { act("wifi scan", () => handler.requestScan("")) }
    onShowingChanged: { asking = ""; typed = ""; typedName = ""; failed = ({}); if (showing && radio) scan() }
    onRadioChanged: if (showing && radio) again.restart()
    Timer { id: again; interval: 1500; onTriggered: np.scan() }
    Timer { running: np.showing && np.radio && np.asking === ""; interval: 15000; repeat: true; onTriggered: np.scan() }

    // what a network asks for: "" (nothing), "password", "more"
    function needs(sec) {
        const S = PlasmaNM.Enums
        if (sec === S.UnknownSecurity || sec === S.NoneSecurity || sec === S.OWE) return ""
        return sec === S.StaticWep || sec === S.WpaPsk || sec === S.Wpa2Psk || sec === S.SAE ? "password" : "more"
    }
    // too short to be right: WPA takes 8 characters or more, WEP 5
    function enough(sec, s) { return s.length >= (sec === PlasmaNM.Enums.StaticWep ? 5 : 8) }

    function press(r) {
        const S = PlasmaNM.Enums
        if (r.st === S.Activated || r.st === S.Activating) { trying = null; act("wifi off " + r.name, () => handler.deactivateConnection(r.path, r.dev)); return }
        if (r.path) {
            begin(r.id, false, r.dev)
            act("wifi on " + r.name, () => handler.activateConnection(r.path, r.dev, r.spec))
            return
        }
        const need = needs(r.sec)
        if (need === "more") { np.more(); return }
        if (need === "") { begin(r.id, true, r.dev); act("wifi join " + r.name, () => handler.addAndActivateConnection(r.dev, r.spec)); return }
        if (asking === r.id) { asking = ""; np.done(); return }
        ask(r.id)
    }
    function ask(id) { typed = ""; typedName = ""; asking = id }
    function begin(id, made, dev) {
        const f = Object.assign({}, failed); delete f[id]; failed = f
        trying = { id: id, made: made, seen: false, path: "", dev: dev || "" }
        slow.restart()
    }
    function join(r) {
        const pw = typed
        if (!enough(r.sec, pw)) return
        begin(r.id, true, r.dev)
        act("wifi join " + r.name + " with a password", () => handler.addAndActivateConnection(r.dev, r.spec, pw))
        np.done()
    }
    // a network that doesn't say its name: NetworkManager's own call (plasma-nm has none for it)
    function joinHidden() {
        const name = typedName.trim(), pw = typed
        if (!name || (pw !== "" && pw.length < 8)) return
        begin("hidden", true)
        act("wifi join hidden " + name, () => {
            const s = v => new DBus.string(v), raw = unescape(encodeURIComponent(name)), a = new Uint8Array(raw.length)
            for (let i = 0; i < raw.length; i++) a[i] = raw.charCodeAt(i)
            const c = { "connection": { "id": s(name), "type": s("802-11-wireless") }, "802-11-wireless": { "ssid": a.buffer, "hidden": new DBus.bool(true) } }
            if (pw) c["802-11-wireless-security"] = { "key-mgmt": s("wpa-psk"), "psk": s(pw) }
            const r = DBus.SystemBus.asyncCall({ service: "org.freedesktop.NetworkManager", path: "/org/freedesktop/NetworkManager", iface: "org.freedesktop.NetworkManager",
                member: "AddAndActivateConnection", arguments: [c, new DBus.objectPath("/"), new DBus.objectPath("/")], signature: "(a{sa{sv}}oo)" })
            r.finished.connect(() => {
                if (np.trying && np.trying.id === "hidden") {
                    if (r.isError) np.fail("Couldn't join it")
                    else np.trying.path = String(r.values && r.values[0] ? r.values[0].value !== undefined ? r.values[0].value : r.values[0] : "")
                }
                r.destroy()
            })
        })
        np.done()
    }
    // how the one being joined is doing, from its row
    function saw(r) {
        const t = trying, S = PlasmaNM.Enums
        if (!t) return
        // (a hidden one shows up in the list under its name once it's tried)
        if (t.id !== r.id && !(t.id === "hidden" && r.path !== "" && (r.path === t.path || r.name === typedName.trim()))) return
        if (r.path) t.path = r.path
        t.dev = r.dev
        if (r.st === S.Activated) joined()
        else if (r.st === S.Activating) t.seen = true
        else if (t.seen) fail("")
    }
    function joined() { trying = null; slow.stop(); asking = ""; typed = ""; typedName = ""; Qt.callLater(np.done) }
    // ...and from its card (the list only has the card's state in words, and can lag behind): 40 to 99 on its way, 60 it asks
    // for a password again: the one it was given was wrong; 100 connected; 120 and 30 it gave up
    Timer {
        running: !!np.trying && np.showing
        interval: 400
        repeat: true
        onTriggered: {
            const t = np.trying
            if (!t || !t.dev) return
            const r = DBus.SystemBus.asyncCall({ service: "org.freedesktop.NetworkManager", path: t.dev, iface: "org.freedesktop.DBus.Properties", member: "Get",
                arguments: [new DBus.string("org.freedesktop.NetworkManager.Device"), new DBus.string("State")], signature: "(ss)" })
            r.finished.connect(() => {
                const st = r.isError ? 0 : Number(r.value)
                r.destroy()
                if (np.trying !== t) return
                t.asks = st === 60 ? (t.asks || 0) + 1 : 0
                if (st >= 40 && st < 100) t.card = true
                if (t.made && t.asks >= 2) np.fail("")
                else if (t.card && st === 100) np.joined()
                else if (t.card && (st === 120 || st === 30)) np.fail("")
            })
        }
    }
    Timer { id: slow; interval: 45000; onTriggered: np.fail("It isn't answering") }
    function fail(why) {
        const t = trying
        if (!t) return
        trying = null
        slow.stop()
        const hadPassword = t.made && typed !== ""
        const f = Object.assign({}, failed)
        f[t.id] = why || (hadPassword ? "Couldn't connect: check the password" : "Couldn't connect")
        failed = f
        if (t.made && t.path) act("wifi forget", () => handler.removeConnection(t.path))
        if (np.log) console.warn("ATOM control wifi failed", t.id, f[t.id])
    }

    // ------------------------------------------------------------------ the look
    component Note: Text {
        Layout.fillWidth: true
        Layout.margins: np.u(6)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: np.pal.fgSmall
        font.family: Tokens.font.ui
        font.pixelSize: np.u(13)
    }
    ColumnLayout {      // off, or no card at all
        visible: !np.device || !np.radio
        Layout.fillWidth: true
        Layout.topMargin: np.u(10); Layout.bottomMargin: np.u(6)
        spacing: np.u(8)
        Note { text: np.device ? "Wi-Fi is off" : "This computer has no Wi-Fi" }
        Push { Layout.alignment: Qt.AlignHCenter; visible: np.device; pal: np.pal; ui: np.ui; text: "Turn on"; strong: true; onClicked: np.turnOn() }
    }
    ColumnLayout {
        id: rows
        visible: np.device && np.radio
        Layout.fillWidth: true
        spacing: np.u(8)
        Repeater {
            model: rowsModel
            delegate: PanelRow {
                id: r
                required property string nid
                readonly property var net: np.info[nid] || ({ id: nid, name: "", st: 0, path: "", dev: "", spec: "", sec: -1, signal: 0 })
                readonly property bool active: net.st === PlasmaNM.Enums.Activated
                busy: net.st === PlasmaNM.Enums.Activating || (!!np.trying && np.trying.id === nid)
                readonly property bool asks: np.asking === nid && !busy && !active
                pal: np.pal; ui: np.ui
                glyph: net.signal > 70 ? "signal_wifi_4_bar" : net.signal > 45 ? "network_wifi_3_bar" : net.signal > 20 ? "network_wifi_2_bar" : "network_wifi_1_bar"
                title: net.name
                open: asks
                bad: !busy && !active && !!np.failed[nid]
                sub: active ? "Connected" : busy ? "Connecting…" : bad ? np.failed[nid] : net.path ? "Saved" : np.needs(net.sec) === "" ? "Open" : "Needs a password"
                on: active
                onClicked: np.press(net)
                end: Text {
                    visible: !r.active && !r.net.path && np.needs(r.net.sec) !== ""
                    text: "lock"
                    color: np.pal.fgDim
                    font.family: Tokens.font.icons
                    font.pixelSize: np.u(16)
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: np.u(8)
                    Field {
                        id: pw
                        pal: np.pal; ui: np.ui
                        placeholder: "Password"
                        secret: true
                        visible: r.asks
                        onVisibleChanged: if (visible) { text = np.typed; Qt.callLater(activate) }
                        Component.onCompleted: if (visible) { text = np.typed; Qt.callLater(activate) }
                        onEdited: np.typed = text
                        onEntered: np.join(r.net)
                        onCancelled: { np.asking = ""; np.done() }
                        onGaveKeys: event => np.leave(event)
                    }
                    Push {
                        pal: np.pal; ui: np.ui
                        text: "Connect"; strong: true
                        enabled: np.enough(r.net.sec, np.typed)
                        onClicked: np.join(r.net)
                    }
                }
            }
        }
        Note { visible: np.showing && rowsModel.count === 0; text: handler.scanning ? "Looking for networks…" : "No networks found" }
        PanelRow {
            id: hid
            busy: !!np.trying && np.trying.id === "hidden"
            visible: np.showing
            pal: np.pal; ui: np.ui
            quiet: true
            open: np.asking === "hidden" && !busy
            glyph: busy ? "wifi_find" : "add"
            title: "Hidden network"
            bad: !busy && !!np.failed["hidden"]
            sub: busy ? "Connecting…" : bad ? np.failed["hidden"] : np.asking === "hidden" ? "Its name and password" : "One that doesn't show its name"
            onClicked: { if (np.asking === "hidden") { np.asking = ""; np.done() } else np.ask("hidden") }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: np.u(8)
                Field {
                    id: hname
                    pal: np.pal; ui: np.ui
                    placeholder: "Name"
                    visible: hid.open
                    onVisibleChanged: if (visible) { text = np.typedName; Qt.callLater(activate) }
                    onEdited: np.typedName = text
                    onEntered: hpw.activate()
                    onCancelled: { np.asking = ""; np.done() }
                    onGaveKeys: event => np.leave(event)
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: np.u(8)
                    Field {
                        id: hpw
                        pal: np.pal; ui: np.ui
                        placeholder: "Password (none: leave it empty)"
                        secret: true
                        visible: hid.open
                        onVisibleChanged: if (visible) text = np.typed
                        onEdited: np.typed = text
                        onEntered: np.joinHidden()
                        onCancelled: { np.asking = ""; np.done() }
                        onGaveKeys: event => np.leave(event)
                    }
                    Push {
                        pal: np.pal; ui: np.ui
                        text: "Connect"; strong: true
                        enabled: np.typedName.trim() !== "" && (np.typed === "" || np.typed.length >= 8)
                        onClicked: np.joinHidden()
                    }
                }
            }
        }
    }
}
