"""The status island's tray menu (qml/Atom/panels/TrayMenu.qml over Atom.Native's TrayMenu) against an app whose tray
icon and menu live in the same process and thread, as plasmashell's own do (tests/qml/traymenu_host.py, with the KDE
platform theme: KStatusNotifierItem serves the menu from its own D-Bus connection on that thread).

The cases it guards (2026-12-14, plasmashell aborted opening its own tray icon's menu):
- libdbusmenu-lxqt's importer waits for the app's AboutToShow in a nested event loop. Run from inside a QML handler
  (the panel's Component.onCompleted, a row's click), whatever that loop let QML destroy died under the running
  handler and Qt aborted ("destroyed while one of its QML signal handlers is in progress"). Here the app's answer
  makes the sheet drop the panel, while its menu and then a submenu are asked for.
- The importer's QDBusInterface asked the app for its interface description with a blocking call, which a menu
  served by the same thread can't answer: a 25 s freeze first.
Then a menu that opens empty and fills in, a submenu, an entry run in the app, and the app quitting with its panel open.

Runs in a private D-Bus session (no service activation) with a bare StatusNotifierWatcher (tools/nested/sniwatcher.py).
Needs python-pyqt6, python-dbus + python-gobject, plasma-integration (the KDE platform theme), Kirigami, and
Atom.Native built from this checkout: pkg/atom-native/build.sh (any ATOM_QML_DEST; its build tree is what's tested),
or ATOM_NATIVE_QML=<a qml folder holding Atom/Native>."""
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HOST = ROOT / "tests" / "qml" / "traymenu_host.py"
QML = ROOT / "tests" / "qml" / "traymenu.qml"
WATCHER = ROOT / "tools" / "nested" / "sniwatcher.py"
SOURCES = [ROOT / "pkg" / "atom-native" / "src" / f for f in ("tray.cpp", "tray.h")]
BUILT = ROOT / "pkg" / "atom-native" / "build" / "qml"
KDE_THEME = [Path(p) / "platformthemes" / "KDEPlasmaPlatformTheme6.so" for p in ("/usr/lib/qt6/plugins", "/usr/lib64/qt6/plugins")]


def native():
    """The qml folder whose Atom.Native is tested, and why not when there's none to test."""
    if os.environ.get("ATOM_NATIVE_QML"):
        return Path(os.environ["ATOM_NATIVE_QML"]), None
    lib = BUILT / "Atom" / "Native" / "libatomnative.so"
    if not lib.exists():
        return None, "needs Atom.Native built from this checkout: pkg/atom-native/build.sh (or ATOM_NATIVE_QML=<qml folder>)"
    if any(s.stat().st_mtime > lib.stat().st_mtime for s in SOURCES):
        return None, "Atom.Native's build is older than tray.cpp: run pkg/atom-native/build.sh (or ATOM_NATIVE_QML=<qml folder>)"
    return BUILT, None


def why_not():
    if not shutil.which("dbus-run-session"):
        return "needs dbus-run-session (dbus)"
    for mod, pkg in (("PyQt6.QtQml", "python-pyqt6"), ("dbus", "python-dbus"), ("gi", "python-gobject")):
        try:
            __import__(mod)
        except ImportError:
            return f"needs {pkg}"
    if not any(p.exists() for p in KDE_THEME):
        return "needs the KDE platform theme (plasma-integration)"
    if not Path("/usr/share/dbus-1/session.conf").exists():
        return "needs /usr/share/dbus-1/session.conf"
    return native()[1]


@unittest.skipIf(why_not(), why_not())
class TrayMenu(unittest.TestCase):
    def test_menu_of_an_icon_in_this_process(self):
        qml_dir, _ = native()
        with tempfile.TemporaryDirectory() as tmp:
            t = Path(tmp)
            # a bus of its own, with service activation off (as tools/nested/run.sh has it)
            conf = Path("/usr/share/dbus-1/session.conf").read_text()
            conf = "\n".join(l for l in conf.splitlines() if "standard_session_servicedirs" not in l and "<include" not in l)
            (t / "session.conf").write_text(conf)
            for d in ("config", "data", "cache", "state"):
                (t / d).mkdir()
            env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QPA_PLATFORMTHEME="kde", QT_FORCE_STDERR_LOGGING="1",
                       QML_IMPORT_PATH=f"{qml_dir}:{ROOT / 'qml'}",
                       XDG_CONFIG_HOME=str(t / "config"), XDG_DATA_HOME=str(t / "data"),
                       XDG_CACHE_HOME=str(t / "cache"), XDG_STATE_HOME=str(t / "state"))
            env.pop("DISPLAY", None)
            env.pop("WAYLAND_DISPLAY", None)
            script = ('"$1" "$2" & w=$!; sleep 0.5; "$1" "$3" "$4"; rc=$?; kill $w 2>/dev/null; exit $rc')
            try:
                run = subprocess.run(["dbus-run-session", f"--config-file={t / 'session.conf'}", "--",
                                      "bash", "-c", script, "bash", sys.executable, str(WATCHER), str(HOST), str(QML)],
                                     env=env, capture_output=True, text=True, timeout=90)
            except subprocess.TimeoutExpired as e:
                self.fail(f"the menu test hung\n{e.stderr or ''}")
        log = run.stdout + run.stderr
        self.assertNotIn("destroyed while one of its QML signal handlers is in progress", log, log)
        self.assertNotIn(run.returncode, (-6, 134, -11, 139), f"the process crashed\n{log}")
        steps = [l.split("traytest ", 1)[1] for l in log.splitlines() if "traytest " in l]
        self.assertFalse([s for s in steps if s.startswith("FAIL")], log)
        self.assertIn("done", steps, log)
        self.assertEqual(run.returncode, 0, log)
        # the panel itself said nothing wrong
        errors = [l for l in log.splitlines() if "TrayMenu.qml" in l]
        self.assertEqual(errors, [], log)


if __name__ == "__main__":
    unittest.main()
