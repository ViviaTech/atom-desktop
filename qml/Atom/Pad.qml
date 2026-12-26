pragma Singleton
import QtQuick
import org.kde.plasma.workspace.dbus as DBus
import Atom.Native

// The shell's half of the game controller (bin/pad.py, atom-plasma-pad.service, which drives the desktop
// with it). It tells the daemon what the shell has open (the launcher and the power page read the
// controller themselves: Shell(kind)) and holds the on-screen keyboard's state, which Keyboard (on each
// screen's dedicated KeyboardWindow, allowed above the lock screen) draws. The daemon talks back on the Bus, topic "pad":
//   { osk: "show" | "hide" | "toggle" | "move" (dx, dy) | "press" (held) | "release" | "shift" | "layer" | "flip" | "used", locked?: bool }
//   { locked: bool }   { action: "power" }   { pointing: bool } (on a surface that reads the controller: the stick was used last, or the D-pad)
//   { action: "gamemenu", window: { id, pid, cls, caption, screen }, pointer, pad, input }   { action: "gamemenu", close: true }
// and types what the keyboard's keys say: Key({code, mods}) a key with its modifiers, Text(s) anything. The
// keyboard's sticky modifiers (Shift, Ctrl, Alt, Super: off, the next key, locked) go to it as Mods(): it holds
// Ctrl, Alt and Shift down while they're on (bin/pad.py Mods), and says "used" when the controller itself typed
// or clicked with them.
QtObject {
    id: pad

    property bool oskShown: false
    property bool locked: false             // KWin's screen locker is active (bin/pad.py watches ScreenSaver.ActiveChanged)
    // the controller is working the keyboard on the lock screen: the pointer goes through it then (KeyboardWindow), as KDE's
    // prompt only stays up for a pointer over the lock screen itself. Left alone for a while, a mouse can click it again
    readonly property bool through: locked && padBusy.running
    property Timer padBusy: Timer { interval: 12000 }
    property string oskScreen: ""           // the screen it shows on: the focused one, when it came up
    property string layer: "letters"        // letters | accents
    property int shift: 0                   // 0 off, 1 the next key, 2 locked (letters)
    property bool altgr: false              // the next key at its AltGr level
    property int ctrl: 0                    // 0 off, 1 the next key, 2 locked (Windows' On-Screen Keyboard's)
    property int alt: 0
    property int meta: 0                    // (Super)
    signal used()                           // the controller typed or clicked with them (the keyboard checks it wasn't on it)
    signal move(int dx, int dy)             // the D-pad, while the keyboard shows (its focus moves)
    signal press(bool held)                 // A down on the focused key (held: its coming up is told too)
    signal release()                        // ...and up
    signal flip()                           // View: the keyboard to the top of the screen, or back down

    function call(member, args) {
        const r = DBus.SessionBus.asyncCall({ service: "org.viviatech.AtomPad", path: "/Pad", iface: "org.viviatech.AtomPad",
                                              member: member, arguments: args })
        r.finished.connect(() => r.destroy())
    }
    // the daemon learns the shell's state (and asks for it with Peek "padShell" when it starts)
    function tell() {
        Bus.set("padShell", { kind: Shell.kind, osk: oskShown })
        const r = DBus.SessionBus.asyncCall({ service: "org.viviatech.AtomPad", path: "/Pad", iface: "org.viviatech.AtomPad",
                                              member: "Shell", arguments: [Shell.kind] })
        r.finished.connect(() => { Gamepad.sticks = !r.isError && (r.value && r.value.value !== undefined ? r.value.value : r.value) === true; r.destroy() })
        call("Osk", [JSON.stringify({ shown: oskShown, screen: oskScreen })])
    }
    // where it comes up: an open shell surface's screen (the launcher minimizes the windows on its own, so the
    // active window is elsewhere), else KWin's active screen as the daemon heard it (the pointer's), else the
    // active window's
    function show(scr) {
        oskScreen = (!locked && Shell.busy && Shell.screen) || scr || Windows.activeScreen || Shell.home("")
                    || (Qt.application.screens.length ? Qt.application.screens[0].name : "")
        shift = ctrl = alt = meta = 0
        altgr = false
        oskShown = true
        tell()
        if (Shell.debug) console.warn("ATOM pad keyboard shown on", oskScreen)
    }
    function hide() {
        if (!oskShown) return
        oskShown = false
        layer = "letters"
        shift = ctrl = alt = meta = 0
        altgr = false
        tell()
        if (Shell.debug) console.warn("ATOM pad keyboard hidden")
    }
    // the launcher's search (either style): the keyboard comes up with it when a controller opened it, and goes with it.
    // The launcher asks: KWin can't tell (Atom's search collects the keys, it has no text field; and the daemon isn't
    // reading the controller while the launcher is open)
    property string searchScreen: ""        // the screen whose search it came up for
    function forSearch(scr, on) {
        if (on) {
            if (!Prefs.moduleEnabled("gamekeeper")) return      // (nobody to type)
            searchScreen = scr
            if (!(oskShown && oskScreen === scr)) show(scr)
        } else if (searchScreen === scr) {
            searchScreen = ""
            if (oskScreen === scr) hide()
        }
    }
    function shownOn(scr) { return oskShown && oskScreen === scr }
    // typing (the daemon presses the keys: they reach the focused text field as a keyboard's would). The nested tests
    // only log it, but for one that has a daemon of its own there ({ dry: false })
    property bool dry: Shell.debug
    function key(code, mods) {
        if (Shell.debug) console.warn("ATOM pad key", code, mods)
        if (dry) return
        call("Key", [JSON.stringify({ code: code, mods: mods || 0 })])
    }
    function text(s) {
        if (Shell.debug) console.warn("ATOM pad text", s)
        if (dry) return
        call("Text", [String(s)])
    }
    // the modifiers: what's on as a key's mods (4 Ctrl, 8 Alt, 16 Super; Shift and AltGr come with the level)
    function mods() { return (ctrl ? 4 : 0) | (alt ? 8 : 0) | (meta ? 16 : 0) }
    function cycle(name) { pad[name] = (pad[name] + 1) % 3 }
    // a key went out: the ones on for one key are spent (locked ones stay)
    function spend() {
        if (shift === 1) shift = 0
        if (ctrl === 1) ctrl = 0
        if (alt === 1) alt = 0
        if (meta === 1) meta = 0
        altgr = false
    }
    function sendMods() {
        const st = { shift: shift, ctrl: ctrl, alt: alt, meta: meta }
        if (Shell.debug) console.warn("ATOM pad mods", JSON.stringify(st))
        if (dry) return
        call("Mods", [JSON.stringify(st)])
    }
    // (once per change: after a key that spends them, the key goes first)
    onShiftChanged: Qt.callLater(sendMods)
    onCtrlChanged: Qt.callLater(sendMods)
    onAltChanged: Qt.callLater(sendMods)
    onMetaChanged: Qt.callLater(sendMods)
    function take(d) {
        if (!d) return
        if (d.dry !== undefined && Shell.debug) dry = !!d.dry
        if (d.locked !== undefined) locked = !!d.locked
        if (d.pointing !== undefined) {
            Gamepad.sticks = true
            Gamepad.pointing = !!d.pointing
            if (Shell.debug) console.warn("ATOM pad pointing", Gamepad.pointing)
            return
        }
        if (d.action === "power") { if (!locked) Shell.toggle("power", Windows.activeScreen || Shell.home(""), null); return }
        if (d.action === "gamemenu") { if (!locked) gameMenu(d); return }
        if (d.pad) padBusy.restart()
        if (d.input === "pad") { Shell.padOpened = Date.now(); return }       // (the launcher opens next: in the pad's look)
        switch (d.osk) {
        case "show": show(d.screen); break
        case "hide": hide(); break
        case "toggle": oskShown ? hide() : show(d.screen); break
        case "move": move(d.dx || 0, d.dy || 0); break
        case "press": press(!!d.held); break
        case "release": release(); break
        case "shift": shift = (shift + 1) % 3; break
        case "used": used(); break
        case "layer": layer = layer === "letters" ? "accents" : "letters"; break
        case "flip": flip(); break
        }
    }
    // Game Keeper's game menu (GameMenu): over the game it was asked for, on that game's screen. Guide held or
    // Meta+Esc again (or Guide tapped in it) closes it
    function gameMenu(d) {
        if (Shell.kind === "gamemenu" || d.close) { Shell.close("gamemenu"); return }
        if (!Prefs.moduleEnabled("gamekeeper")) return     // (no GameMenu is made then)
        if (Shell.kind === "launcher" || Shell.kind === "power") return
        const w = d.window || {}
        Shell.open("gamemenu", w.screen || Windows.activeScreen || Shell.home(""), null,
                   { window: w, pointer: !!d.pointer, pad: d.pad !== false, input: d.input || "pad" })
    }
    // keys pressed together then let go (evdev codes), into the focused window: the game menu's game tools
    function tap(codes) {
        if (Shell.debug) { console.warn("ATOM pad tap", JSON.stringify(codes)); return }
        call("Tap", [JSON.stringify(codes || [])])
    }
    // the game menu's "Use the pointer" (want "desktop") and "Give the game the controller" ("game"), for its window
    function choose(wid, want) {
        if (Shell.debug) { console.warn("ATOM pad choose", wid, want); return }
        const r = DBus.SessionBus.asyncCall({ service: "org.viviatech.AtomPad", path: "/Pad", iface: "org.viviatech.AtomPad",
                                              member: "Choose", arguments: [String(wid), String(want)] })
        r.finished.connect(() => r.destroy())
    }
    property Connections busWatch: Connections {
        target: Bus
        function onMessage(topic, data) { if (topic === "pad") pad.take(data) }
    }
    property Connections shellWatch: Connections {
        target: Shell
        function onKindChanged() { pad.tell() }
    }
    Component.onCompleted: tell()           // (plasmashell started again: the keyboard isn't up any more)
}
