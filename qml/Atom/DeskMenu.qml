pragma Singleton
import QtQuick
import Rice
import Atom.Native

// What a right click on the desktop offers of Atom's: the Theme page, the taskbar's editor, Settings, where KDE has its
// wallpaper window, its edit mode and its list of widgets. Those stay, one step further, in "Plasma Options"
// (Atom.Native's DesktopMenu puts them there as the menu opens).
QtObject {
    id: menu
    // (the names are written as KDE writes a menu's)
    readonly property var entries: [
        Shell.launcherHost ? { id: "theme", text: "Wallpaper and Theme…", icon: "preferences-desktop-wallpaper" } : null,
        { id: "taskbar", text: "Edit Taskbar…", icon: "configure" },
        { id: "settings", text: "Settings…", icon: "preferences-system" },
    ].filter(e => !!e)
    onEntriesChanged: DesktopMenu.entries = entries

    // corona: Plasma's own, from whatever widget hosts the shell
    function start(corona) {
        if (!corona) return
        DesktopMenu.plasmaText = "Plasma Options"
        DesktopMenu.entries = entries
        DesktopMenu.follow(corona)
    }
    function chosen(id, screen, bar) {
        if (Shell.debug) console.warn("ATOM desktop menu", id, screen, bar)
        if (id === "theme") {
            Bus.set("themeOpen", { tab: "walls", at: Date.now() / 1000 })       // (the launcher reads it as it opens)
            Shell.open("launcher", screen, Shell.island("launcher", screen), { input: "pointer" })
        } else if (id === "taskbar")
            Bus.send("atombar", { bar: bar, op: "edit" })
        else if (id === "settings" && !Shell.debug)
            sh.exec("settings", [sh.home + "/.config/plasma-rice/bin/systemsettings"])
    }
    property RiceShell sh: RiceShell {}
    property Connections watch: Connections {
        target: DesktopMenu
        function onChosen(id, screen, bar) { menu.chosen(id, screen, bar) }
        function onOpened(texts) { if (Shell.debug) console.warn("ATOM desktop menu opened", JSON.stringify(texts)) }
    }
}
