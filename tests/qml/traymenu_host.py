#!/usr/bin/env python3
"""The process tests/test_tray_menu.py runs: tests/qml/traymenu.qml (Atom's tray menu panel and the steps), and a
pretend app whose tray icon and menu live in this same process and thread, as plasmashell's own do. Run it with
QT_QPA_PLATFORMTHEME=kde: the KDE platform theme serves a QSystemTrayIcon through KStatusNotifierItem, from its
own D-Bus connection on this thread (what made the importer freeze, then crash). The QML reaches the app as
`pretendApp`: its menu's aboutToShow() and subAboutToShow() signals fire while the app answers AboutToShow,
pings counts "Ping" clicks, quit() takes the icon away.

    traymenu_host.py QML_FILE      (exit 0 = every step passed; the QML prints them)
"""
import sys

from PyQt6.QtCore import QObject, QUrl, pyqtProperty, pyqtSignal, pyqtSlot
from PyQt6.QtGui import QColor, QIcon, QPixmap
from PyQt6.QtQml import QQmlApplicationEngine
from PyQt6.QtWidgets import QApplication, QMenu, QSystemTrayIcon


class PretendApp(QObject):
    aboutToShow = pyqtSignal()
    subAboutToShow = pyqtSignal()
    pingsChanged = pyqtSignal()

    def __init__(self):
        super().__init__()
        self._pings = 0
        self.menu = QMenu()
        self.menu.addAction("Alpha")
        self.sub = self.menu.addMenu("More")
        self.sub.addAction("Beta")
        self.menu.addAction("Ping").triggered.connect(self.ping)
        self.menu.aboutToShow.connect(self.aboutToShow)
        self.sub.aboutToShow.connect(self.subAboutToShow)
        pix = QPixmap(32, 32)
        pix.fill(QColor("#55b0e0"))
        self.tray = QSystemTrayIcon(QIcon(pix))
        self.tray.setToolTip("traytest")
        self.tray.setContextMenu(self.menu)
        self.tray.show()

    def ping(self):
        self._pings += 1
        self.pingsChanged.emit()

    @pyqtProperty(int, notify=pingsChanged)
    def pings(self):
        return self._pings

    @pyqtSlot()
    def quit(self):
        self.tray.hide()


def main():
    app = QApplication(sys.argv[:1])
    app.setQuitOnLastWindowClosed(False)
    app.setQuitLockEnabled(False)      # (the icon's hide() takes and drops a quit lock: no window, so it would quit)
    pretend = PretendApp()
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("pretendApp", pretend)
    engine.load(QUrl.fromLocalFile(sys.argv[1]))
    if not engine.rootObjects():
        print("traytest FAIL the page didn't load", file=sys.stderr, flush=True)
        return 2
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
