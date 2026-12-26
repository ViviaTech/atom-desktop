pragma Singleton
import QtQuick
import org.kde.plasma.workspace.dbus as DBus

// The keys that open the shell's panels: every one that somebody may open from anywhere (Shell.panels: all but the `inner` ones) is
// an action of "Atom Desktop"'s in KDE's shortcut service, so Atom's keys (atom/keys.py) and KDE's shortcuts page are where it gets
// one, or another, or none. The key its add-on asks for (Meta+S the control center, Meta+V the clipboard) is given once, the first
// time, and only while nobody has it (never one of yours); after that KDE remembers what you made of it.
// `text(kind)` is the key as it is now, for the hints on the taskbar.
QtObject {
    id: hk
    readonly property string component: "atom_desktop"      // (atom/uninstall.py takes its keys away)
    readonly property var actions: {            // kind -> { id, name, key: the one it asks for, as Qt's number (0: none) }
        const out = {}
        for (const t of Prefs.things("panel"))
            if (!t.inner) out[t.key] = { id: t.action || t.key, name: t.name, key: t.keys ? meta + t.keys.charCodeAt(t.keys.length - 1) : 0 }
        return out
    }
    onActionsChanged: if (on && service.registered) register()
    property var known: ({})                    // ... as KDE's service was told of them
    readonly property int meta: 0x10000000
    property var bound: ({})                    // kind -> the key it has, as Qt's number (0: none)

    function text(k) { return words(bound[k === "quick" ? "control" : k] || 0) }
    // " · Meta+N", to go after a hint's words; nothing while there's no key
    function after(k) { const t = text(k); return t ? "  ·  " + t : "" }
    readonly property var named: ({ 0x20: "Space", 0x01000001: "Tab", 0x01000002: "Tab", 0x01000003: "Backspace", 0x01000004: "Return", 0x01000005: "Enter", 0x01000006: "Ins", 0x01000007: "Del",
        0x01000008: "Pause", 0x01000009: "Print", 0x01000010: "Home", 0x01000011: "End", 0x01000012: "Left", 0x01000013: "Up", 0x01000014: "Right", 0x01000015: "Down", 0x01000016: "PgUp", 0x01000017: "PgDown" })
    function words(code) {
        const c = code & 0x01ffffff
        const key = c > 0x20 && c < 0x7f ? String.fromCharCode(c) : c >= 0x01000030 && c <= 0x01000052 ? "F" + (c - 0x0100002f) : named[c] || ""
        if (!key) return ""
        return [[meta, "Meta"], [0x04000000, "Ctrl"], [0x08000000, "Alt"], [0x02000000, "Shift"]].filter(m => code & m[0]).map(m => m[1]).concat(key).join("+")
    }

    // The keys of what KWin runs, for the Customize page: { kind: its action in KDE's service }. Asked for while that's open (ears()).
    readonly property var kwins: ({ switcher: ["kwin", "Walk Through Windows", "KWin", "Walk Through Windows"] })
    function ears() {
        for (const k in kwins)
            ask("shortcut", [kwins[k]], "(as)", keys => take(k, first(Array.from(keys || []).map(c => Number(plain(c))))))
    }
    function first(codes) { return codes.find(c => c && c !== (meta | 0x01000001)) || codes.find(c => c) || 0 }      // (KDE keeps them in no order: Super+Tab is its second one)

    property bool on: false
    function start() { on = true; if (service.registered) register() }
    function ask(member, args, signature, then) {
        const r = DBus.SessionBus.asyncCall({ service: "org.kde.kglobalaccel", path: "/kglobalaccel", iface: "org.kde.KGlobalAccel",
                                              member: member, arguments: args, signature: signature })
        r.finished.connect(() => {
            if (r.isError) console.warn("Atom: KDE's shortcuts:", member, r.error.message)
            else if (then) then(r.value)
            r.destroy()
        })
    }
    // (over D-Bus a value comes in a box: { value })
    function plain(v) { return v && v.value !== undefined ? v.value : v }
    function kindOf(id) { return Object.keys(actions).find(k => actions[k].id === String(plain(id))) || "" }
    function naming(a) { return [component, a.id, "Atom Desktop", a.name] }
    function register() {
        for (const k in known)
            if (!actions[k]) { ask("setInactive", [naming(known[k])], "(as)"); const left = Object.assign({}, bound); delete left[k]; bound = left }        // (its add-on is off)
        for (const k in actions) {
            const a = actions[k], id = naming(a)
            if (JSON.stringify(known[k]) === JSON.stringify(a)) continue
            ask("doRegister", [id], "(as)", () => ask("getGlobalShortcutsByKey", [new DBus.int32(a.key || meta)], "(i)", holders => {
                const free = a.key && Array.from(holders || []).every(h => plain(h[2]) === component && plain(h[0]) === a.id)
                // 8: its default, for "Defaults" on KDE's page; 2: it's here, with the keys KDE has for it (these, the first time)
                ask("setShortcut", [id, free ? [a.key] : [], new DBus.uint32(8)], "(asaiu)")
                ask("setShortcut", [id, free ? [a.key] : [], new DBus.uint32(2)], "(asaiu)", keys => {
                    take(k, keys && keys.length ? Number(plain(keys[0])) : 0)
                    for (const w of heirs.filter(h => h.kind === k)) inherit(w.widget, k)
                    heirs = heirs.filter(h => h.kind !== k)
                })
            }))
        }
        known = actions
    }
    // From when a panel's key was its widget's on the taskbar: what widget number `widget` has is its panel's now, in place of
    // the one that asked for itself (the person chose this one).
    property var heirs: []                      // [{ widget, kind }]: until the panel is known to KDE
    function inherit(widget, kind) {
        if (bound[kind] === undefined) { heirs = heirs.concat([{ widget: widget, kind: kind }]); return }
        const its = ["plasmashell", "activate widget " + widget, "plasmashell", "activate widget " + widget]
        ask("shortcut", [its], "(as)", keys => {
            const code = keys && keys.length ? Number(plain(keys[0])) : 0
            if (!code) return
            ask("setForeignShortcut", [its, []], "(asai)", () => {
                if (Shell.debug) console.warn("ATOM key", kind, "has", words(code), "of widget", widget)
                if (actions[kind]) ask("setForeignShortcut", [naming(actions[kind]), [code]], "(asai)")        // (said back: `changed`)
            })
        })
    }
    function take(k, code) {
        if (bound[k] === code) return
        const next = Object.assign({}, bound)
        next[k] = code
        bound = next
        if (Shell.debug) console.warn("ATOM key", k, words(code) || "none")
    }
    function press(k) {
        const scr = Shell.home(Qt.application.screens[0].name)
        // (a bar with the small panel in place of the status island: that's its control center)
        if (k === "control" && !Shell.island("control", scr) && Shell.island("quick", scr)) k = "quick"
        Shell.toggle(k, scr)
    }

    property DBus.DBusServiceWatcher service: DBus.DBusServiceWatcher {     // (again when KWin, which has it, comes back)
        busType: DBus.BusType.Session
        watchedService: "org.kde.kglobalaccel"
        onRegisteredChanged: { hk.known = ({}); if (registered && hk.on) hk.register() }
    }
    property DBus.SignalWatcher pressed: DBus.SignalWatcher {
        enabled: hk.on
        busType: DBus.BusType.Session
        service: "org.kde.kglobalaccel"
        path: "/component/" + hk.component
        iface: "org.kde.kglobalaccel.Component"
        function dbusglobalShortcutPressed(component, action, time) { const k = hk.kindOf(action); if (k) hk.press(k) }
        function dbusglobalShortcutReleased() {}        // (unheard, Plasma says so in the log at every press)
    }
    property DBus.SignalWatcher changed: DBus.SignalWatcher {
        enabled: hk.on
        busType: DBus.BusType.Session
        service: "org.kde.kglobalaccel"
        path: "/kglobalaccel"
        iface: "org.kde.KGlobalAccel"
        function dbusyourShortcutsChanged(id, keys) {
            const of = Object.keys(hk.kwins).find(k => hk.kwins[k][0] === String(hk.plain(id[0])) && hk.kwins[k][1] === String(hk.plain(id[1])))
            if (of) hk.take(of, hk.first(Array.from(keys || []).map(c => Number(hk.plain(c[0][0])))))
            if (String(hk.plain(id[0])) !== hk.component) return
            const k = hk.kindOf(id[1])
            if (k) hk.take(k, keys && keys.length ? Number(hk.plain(keys[0][0][0])) : 0)
        }
    }
}
