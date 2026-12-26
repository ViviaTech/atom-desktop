pragma Singleton
import QtQuick
import Atom.Native

// What a right click on the desktop offers of Atom's: the Customize page, the taskbar's place on it, Settings, where KDE has its
// wallpaper window, its edit mode and its list of widgets. Those stay, one step further, in "Plasma Options"
// (Atom.Native's DesktopMenu puts them there as the menu opens).
QtObject {
    id: menu
    // (the names are written as KDE writes a menu's)
    readonly property var entries: [
        { id: "customize", text: "Customize…", icon: "preferences-desktop-theme-global" },
        { id: "taskbar", text: "Edit Taskbar…", icon: "configure" },
        { id: "settings", text: "Settings…", icon: "preferences-system" },
    ]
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
        if (id === "customize")
            Shell.customize([], screen)
        else if (id === "taskbar")
            Shell.customize(["taskbar"], screen, bar)
        else if (id === "settings")
            Shell.settings("")
    }
    property Connections watch: Connections {
        target: DesktopMenu
        function onChosen(id, screen, bar) { menu.chosen(id, screen, bar) }
        function onOpened(texts) { if (Shell.debug) console.warn("ATOM desktop menu opened", JSON.stringify(texts)) }
    }
}
