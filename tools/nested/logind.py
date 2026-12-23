#!/usr/bin/env python3
"""A stand-in logind for a nested session, on a system bus of its own (never this machine's: it refuses). seat0's session is
the test's user's until a line on stdin says "other", and again after "ours".

    logind.py       (DBUS_SYSTEM_BUS_ADDRESS: the nested one, run.sh's ATOM_NESTED_LOCK sets it)
"""
import os
import sys

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

if "atom-nested" not in os.environ.get("DBUS_SYSTEM_BUS_ADDRESS", ""):
    sys.exit("logind.py: only on a nested session's own system bus")
NAME, ROOT, PROPS = "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.DBus.Properties"
DBusGMainLoop(set_as_default=True)
bus = dbus.SystemBus()
front = "ours"


def session(which):
    return dbus.Struct((which, dbus.ObjectPath(f"{ROOT}/session/{which}")), signature="so")


class Thing(dbus.service.Object):
    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        path = self._object_path
        if name == "ActiveSession":
            return session(front)
        if name == "User":
            uid = os.getuid() + path.endswith("other")
            return dbus.Struct((dbus.UInt32(uid), dbus.ObjectPath(f"{ROOT}/user/_{uid}")), signature="uo")
        raise dbus.DBusException("no such property", name="org.freedesktop.DBus.Error.UnknownProperty")

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, iface, changed, gone):
        pass


name = dbus.service.BusName(NAME, bus)
seat, *_sessions = [Thing(bus, f"{ROOT}/{p}") for p in ("seat/seat0", "session/ours", "session/other")]


def said(source, _cond):
    global front
    line = source.readline().strip()
    if line in ("ours", "other"):
        front = line
        seat.PropertiesChanged(f"{NAME}.Seat", {"ActiveSession": session(front)}, dbus.Array([], signature="s"))
    return bool(line)


GLib.io_add_watch(sys.stdin, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, said)
print("up", flush=True)
GLib.MainLoop().run()
