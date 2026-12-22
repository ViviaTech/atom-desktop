#!/usr/bin/env python3
"""A pretend app with a tray icon, for the nested tests: trayapp.py NAME [--window] [--menu]. The tray icon's id and
the window's app id are both NAME; a click on the icon prints "NAME activated" (that's the app being asked
to open itself: the shell does that only when the app has no window). --menu gives the icon a menu of its own
(D-Bus, as Steam's and Discord's) with a submenu; an entry picked prints "NAME picked ENTRY"."""
import sys

from PyQt6.QtGui import QColor, QGuiApplication, QIcon, QPixmap
from PyQt6.QtWidgets import QApplication, QLabel, QMenu, QSystemTrayIcon

name = sys.argv[1]
QGuiApplication.setDesktopFileName(name)
app = QApplication(sys.argv)
app.setApplicationName(name)
app.setQuitOnLastWindowClosed(False)

pix = QPixmap(64, 64)
pix.fill(QColor({"trayalpha": "#e0556b", "traybeta": "#55b0e0", "traygamma": "#8be055"}.get(name, "#cccccc")))
tray = QSystemTrayIcon(QIcon(pix))
tray.setToolTip(name)
tray.activated.connect(lambda reason: print(name, "activated", reason.name, flush=True))
if "--menu" in sys.argv:
    menu = QMenu()
    for entry in ("Library", "Friends", "Settings"):
        menu.addAction(entry, lambda e=entry: print(name, "picked", e, flush=True))
    menu.addMenu("Status").addAction("Online")
    menu.addSeparator()
    menu.addAction("Exit", lambda: print(name, "picked Exit", flush=True))
    tray.setContextMenu(menu)
tray.show()

if "--window" in sys.argv:
    win = QLabel(name)
    win.setWindowTitle(name)
    win.resize(480, 300)
    win.show()

print(name, "up, tray", QSystemTrayIcon.isSystemTrayAvailable(), flush=True)
sys.exit(app.exec())
