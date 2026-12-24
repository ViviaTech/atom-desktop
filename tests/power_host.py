#!/usr/bin/env python3
"""Stand-ins for what ends a session, for tests/test_power.py: on a private "system" bus logind (it refuses while
somebody blocks, as systemd does), on a private session bus systemd's user manager, ksmserver and KWin (they say yes to
closing) and, with --helper, a stand-in for KDE's own org.kde.Shutdown that stays as the real one does when it's refused.

    power_host.py RUN_DIR [--helper]        prints "ready", then one line per call that matters ("logind PowerOff ok")

RUN_DIR/blocks.json is who blocks what, read at every call: [[what, who, why, mode, uid, pid], ...]; an entry whose
pid is gone doesn't count any more, as in logind. The buses' addresses come from the environment, and it only runs on private
ones: the machine it's tested on must never go down.
"""
import json
import os
import sys
from pathlib import Path

import dbus
import dbus.bus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

LOGIN = "org.freedesktop.login1"
MANAGER = LOGIN + ".Manager"
DM = "org.freedesktop.DisplayManager"
SYSTEMD = "org.freedesktop.systemd1"
PROPS = "org.freedesktop.DBus.Properties"
RUN = Path(sys.argv[1])


def say(*a):
    print(*a, flush=True)


def blocks():
    try:
        rows = json.loads((RUN / "blocks.json").read_text())
    except (OSError, ValueError):
        rows = []
    return [r for r in rows if Path(f"/proc/{r[5]}").exists()]


class Logind(dbus.service.Object):
    down = False

    def can(self, what):
        return "inhibited" if any(what in r[0].split(":") and r[3] == "block" for r in blocks()) else "yes"

    def end(self, name, what):
        if self.can(what) != "yes":
            say("logind", name, "refused")
            raise dbus.DBusException("Interactive authentication required.",
                                     name="org.freedesktop.DBus.Error.InteractiveAuthorizationRequired")
        self.down = True
        say("logind", name, "ok")

    @dbus.service.method(MANAGER, in_signature="b")
    def PowerOff(self, interactive):
        self.end("PowerOff", "shutdown")

    @dbus.service.method(MANAGER, in_signature="b")
    def Reboot(self, interactive):
        self.end("Reboot", "shutdown")

    @dbus.service.method(MANAGER, out_signature="s")
    def CanPowerOff(self):
        return self.can("shutdown")

    @dbus.service.method(MANAGER, out_signature="s")
    def CanReboot(self):
        return self.can("shutdown")

    @dbus.service.method(MANAGER, out_signature="a(ssssuu)")
    def ListInhibitors(self):
        return dbus.Array([tuple(r) for r in blocks()], signature="(ssssuu)")

    @dbus.service.method(MANAGER, out_signature="s")
    def CanHibernate(self):
        return "yes"

    @dbus.service.method(MANAGER, out_signature="a(sussussbto)")
    def ListSessionsEx(self):       # (RUN_DIR/sessions.json: [[id, uid, user, class], ...])
        rows = json.loads((RUN / "sessions.json").read_text())
        return dbus.Array([(i, uid, user, "seat0", 1, cls, "tty2", False, 0, "/s") for i, uid, user, cls in rows], signature="(sussussbto)")

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        return {"PreparingForShutdown": dbus.Boolean(self.down)}[name]


class Seat(dbus.service.Object):
    """The login manager's seat."""

    @dbus.service.method(DM + ".Seat")
    def SwitchToGreeter(self):
        say("seat SwitchToGreeter")

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        return {"CanSwitch": dbus.Boolean(True)}[name]


class Units(dbus.service.Object):
    """The user manager: plasma-workspace.target runs until graphical-session.target is stopped."""
    active = True

    @dbus.service.method(SYSTEMD + ".Manager", in_signature="s", out_signature="o")
    def GetUnit(self, name):
        return dbus.ObjectPath("/org/freedesktop/systemd1/unit/session")

    @dbus.service.method(SYSTEMD + ".Manager", in_signature="ss", out_signature="o")
    def StopUnit(self, name, mode):
        say("systemd stops", name)
        self.active = False
        return dbus.ObjectPath("/org/freedesktop/systemd1/job/1")


class Unit(dbus.service.Object):
    def __init__(self, bus, path, units):
        super().__init__(bus, path)
        self.units = units

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        if name == "Job":
            return dbus.Struct((dbus.UInt32(0), dbus.ObjectPath("/")), signature="uo")
        return "active" if self.units.active else "inactive"


class Ksmserver(dbus.service.Object):
    @dbus.service.method("org.kde.KSMServerInterface", out_signature="b")
    def closeSession(self):
        return True


class Kwin(dbus.service.Object):
    @dbus.service.method("org.kde.KWin.Session", out_signature="b")
    def closeWaylandWindows(self):
        return True


class Helper(dbus.service.Object):
    """org.kde.Shutdown once it has asked and was refused: it stays."""


def main():
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    for var in ("DBUS_SYSTEM_BUS_ADDRESS", "DBUS_SESSION_BUS_ADDRESS"):
        if str(RUN) not in os.environ.get(var, ""):
            sys.exit(f"{var} isn't the test's own bus: not running")
    system, session = dbus.SystemBus(), dbus.SessionBus()
    names = [dbus.service.BusName(LOGIN, system), dbus.service.BusName(DM, system), dbus.service.BusName(SYSTEMD, session),
             dbus.service.BusName("org.kde.ksmserver", session), dbus.service.BusName("org.kde.KWin", session)]
    units = Units(session, "/org/freedesktop/systemd1")
    objects = [Logind(system, "/org/freedesktop/login1"), Seat(system, "/org/freedesktop/DisplayManager/Seat0"), units, Unit(session, "/org/freedesktop/systemd1/unit/session", units),
               Ksmserver(session, "/KSMServer"), Kwin(session, "/Session")]
    if "--helper" in sys.argv:
        names.append(dbus.service.BusName("org.kde.Shutdown", session))
        objects.append(Helper(session, "/Shutdown"))
        units.active = False
    say("ready")
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
