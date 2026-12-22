#!/usr/bin/env python3
"""The process tests/test_tray_icons.py runs: Atom.Native's Tray and, in a process of its own, a pretend app whose
tray icon is a name in an icon folder of its own (IconThemePath), a new one each time it changes (as an app that draws a
number on its icon does), or, with `flat`, one name in a folder with no theme's layout, drawn again.

    trayicon_host.py QML_FOLDER ICON_FOLDER [flat]     prints JSON: the colours the tray showed, one per drawing, and
                                                       how often the folder is among Qt's icon folders in the end
    trayicon_host.py --app ICON_FOLDER [flat]          the app: draws a new icon at each line on stdin
"""
import base64
import json
import subprocess
import sys
from pathlib import Path

COLOURS = ["#ff0000", "#00ff00", "#0000ff", "#ffff00", "#ff00ff"]


def app(folder, flat):
    import dbus
    import dbus.service
    from dbus.mainloop.glib import DBusGMainLoop
    from gi.repository import GLib
    from PyQt6.QtGui import QColor, QImage

    class Item(dbus.service.Object):
        @dbus.service.method(dbus.PROPERTIES_IFACE, in_signature="s", out_signature="a{sv}")
        def GetAll(self, iface):
            return {"Id": "drawer", "Title": "Drawer", "Status": "Active", "IconName": name, "IconThemePath": folder}

        @dbus.service.signal("org.kde.StatusNotifierItem", signature="")
        def NewIcon(self): pass

    def draw(colour):
        img = QImage(64, 64, QImage.Format.Format_ARGB32)
        img.fill(QColor(colour))
        icons.mkdir(parents=True, exist_ok=True)
        name = "drawer" if flat else f"drawer-{colour[1:]}"
        img.save(f"{icons}/{name}.png")
        return name

    icons = Path(folder) if flat else Path(folder) / "hicolor/64x64/apps"
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    name = draw(COLOURS[0])
    item = Item(bus, "/StatusNotifierItem")
    bus.get_object("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher").RegisterStatusNotifierItem(
        bus.get_unique_name(), dbus_interface="org.kde.StatusNotifierWatcher")
    left = COLOURS[1:]

    def again(*_):
        nonlocal name
        if not sys.stdin.readline():
            loop.quit()
            return False
        name = draw(left.pop(0))
        item.NewIcon()
        return True

    loop = GLib.MainLoop()
    GLib.io_add_watch(sys.stdin, GLib.IO_IN | GLib.IO_HUP, again)
    loop.run()


def host(qml, folder, *flat):
    from PyQt6.QtCore import QTimer, QUrl
    from PyQt6.QtGui import QIcon, QImage
    from PyQt6.QtQml import QQmlApplicationEngine
    from PyQt6.QtWidgets import QApplication

    gui = QApplication(sys.argv[:1])
    QIcon.setThemeSearchPaths(["/usr/share/icons"])         # (hicolor's index.theme: the theme an app's own icons are in)
    QIcon.setThemeName("hicolor")
    engine = QQmlApplicationEngine()
    engine.addImportPath(qml)
    engine.load(QUrl.fromLocalFile(str(Path(__file__).with_name("trayicon.qml"))))
    tray = engine.rootObjects()[0]
    pretend = subprocess.Popen([sys.executable, __file__, "--app", folder, *flat], stdin=subprocess.PIPE, text=True)
    seen = []

    def look():
        row = next((r for r in (tray.objectAt(i) for i in range(tray.property("count"))) if r.property("appId") == "drawer"), None)
        src = row.property("iconSource") if row else ""
        if not src:
            return
        img = QImage()
        img.loadFromData(base64.b64decode(src.split(",", 1)[1]))
        colour = img.pixelColor(32, 32).name()
        if colour != (seen or [""])[-1]:
            seen.append(colour)
            if len(seen) < len(COLOURS):
                pretend.stdin.write("\n")
                pretend.stdin.flush()
            else:
                done()

    def done():
        print(json.dumps({"seen": seen, "times": QIcon.themeSearchPaths().count(folder)}), flush=True)
        gui.quit()

    every = QTimer(interval=20)
    every.timeout.connect(look)
    every.start()
    QTimer.singleShot(8000, done)
    gui.exec()
    pretend.kill()


if __name__ == "__main__":
    app(sys.argv[2], "flat" in sys.argv[3:]) if sys.argv[1] == "--app" else host(*sys.argv[1:])
