import QtQuick
import org.kde.plasma.workspace.dbus as DBus
import Atom

// Night light, KWin's own: switched in its settings (it may not be set up at all yet).
ControlSwitch {
    id: s
    function enter() { read() }
    function read() {
        const r = DBus.SessionBus.asyncCall({ service: "org.kde.KWin", path: "/org/kde/KWin/NightLight", iface: "org.freedesktop.DBus.Properties",
            member: "Get", arguments: [new DBus.string("org.kde.KWin.NightLight"), new DBus.string("running")], signature: "(ss)" })
        r.finished.connect(() => { if (!r.isError) s.on = r.value === true; r.destroy() })
    }
    // KWin reads it again only when told so by KConfig (--notify), not on a reconfigure. The key goes first, so the write is a change
    // even when the file had that value already and KWin didn't.
    function press() {
        const want = !on, key = ["--file", "kwinrc", "--group", "NightColor", "--key", "Active"]
        act("night", () => {
            on = want
            run(["kwriteconfig6", ...key, "--delete"], () => run(["kwriteconfig6", ...key, String(want), "--notify"], () => again.restart()))
        })
    }
    Timer { id: again; interval: 700; onTriggered: s.read() }        // (KWin takes it in on its own time)
}
