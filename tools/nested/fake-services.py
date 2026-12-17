#!/usr/bin/env python3
"""Stand-ins for the nested session's D-Bus (its bus has no PowerDevil, and no media players):

  - org.kde.ScreenBrightness (PowerDevil's API, as Plasma's brightness control plugin reads it): the displays given
    with --display NAME:LABEL:INTERNAL:PERCENT, each answering SetBrightness after --lag ms (a DDC monitor is slow);
  - an MPRIS player (--player IDENTITY:TITLE:ARTIST), playing.

Every call is printed ("fake brightness display0 4200 ctx ..."), so a test can count the writes. Run it only on the
nested bus (tools/nested/run.sh's env.sh sets DBUS_SESSION_BUS_ADDRESS): it refuses the user's own session bus.

  fake-services.py --display display0:"ASUSTek COMPUTER INC VG27AQA1A":0:60 --display display1:"Built-in Screen":1:80 \\
                   --player "Zen:Lo-fi beats to relax to:Lofi Girl" --lag 120
"""
import argparse
import os
import sys

import dbus
import dbus.bus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

BR = "org.kde.ScreenBrightness"
BRD = "org.kde.ScreenBrightness.Display"
PROPS = "org.freedesktop.DBus.Properties"


def say(*a):
    print("fake", *a, flush=True)


class Props(dbus.service.Object):
    """org.freedesktop.DBus.Properties over a dict per interface."""

    def __init__(self, bus, path):
        super().__init__(bus, path)
        self.props = {}

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        return self.props.get(iface, {})[name]

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return dbus.Dictionary(self.props.get(iface, {}), signature="sv")

    @dbus.service.method(PROPS, in_signature="ssv")
    def Set(self, iface, name, value):
        self.props.setdefault(iface, {})[name] = value
        self.PropertiesChanged(iface, {name: value}, [])

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, iface, changed, invalidated):
        pass


class Root(Props):
    def __init__(self, bus, names):
        super().__init__(bus, "/org/kde/ScreenBrightness")
        self.props[BR] = {"DisplaysDBusNames": dbus.Array(names, signature="s")}

    @dbus.service.signal(BR, signature="siss")
    def BrightnessChanged(self, name, value, client, ctx):
        pass

    @dbus.service.signal(BR, signature="sii")
    def BrightnessRangeChanged(self, name, mx, value):
        pass

    @dbus.service.signal(BR, signature="s")
    def DisplayAdded(self, name):
        pass

    @dbus.service.signal(BR, signature="s")
    def DisplayRemoved(self, name):
        pass

    @dbus.service.method(BR, in_signature="du")
    def AdjustBrightnessRatio(self, delta, flags):
        say("brightness ratio", delta)

    @dbus.service.method(BR, in_signature="dus")
    def AdjustBrightnessRatioWithContext(self, delta, flags, ctx):
        say("brightness ratio", delta, "ctx", ctx)

    @dbus.service.method(BR, in_signature="uu")
    def AdjustBrightnessStep(self, step, flags):
        say("brightness step", step)

    @dbus.service.method(BR, in_signature="uus")
    def AdjustBrightnessStepWithContext(self, step, flags, ctx):
        say("brightness step", step, "ctx", ctx)


class Display(Props):
    def __init__(self, bus, root, name, label, internal, percent, lag):
        super().__init__(bus, "/org/kde/ScreenBrightness/" + name)
        self.root, self.name, self.lag = root, name, lag
        self.props[BRD] = {"Label": dbus.String(label), "IsInternal": dbus.Boolean(internal),
                           "Brightness": dbus.Int32(percent * 100), "MaxBrightness": dbus.Int32(10000)}

    def _set(self, value, client, ctx):
        say("brightness", self.name, value, "ctx", ctx)

        def apply():
            self.props[BRD]["Brightness"] = dbus.Int32(value)
            self.PropertiesChanged(BRD, {"Brightness": dbus.Int32(value)}, [])
            self.root.BrightnessChanged(self.name, value, client, ctx)
            return False
        GLib.timeout_add(self.lag, apply)

    @dbus.service.method(BRD, in_signature="iu", sender_keyword="sender")
    def SetBrightness(self, value, flags, sender=None):
        self._set(int(value), sender or "", "")

    @dbus.service.method(BRD, in_signature="ius", sender_keyword="sender")
    def SetBrightnessWithContext(self, value, flags, ctx, sender=None):
        self._set(int(value), sender or "", str(ctx))


MP = "org.mpris.MediaPlayer2"
MPP = "org.mpris.MediaPlayer2.Player"


class Player(Props):
    def __init__(self, bus, identity, title, artist):
        super().__init__(bus, "/org/mpris/MediaPlayer2")
        self.props[MP] = {"Identity": dbus.String(identity), "DesktopEntry": dbus.String(identity.lower()),
                          "CanQuit": False, "CanRaise": False, "HasTrackList": False,
                          "SupportedUriSchemes": dbus.Array([], signature="s"), "SupportedMimeTypes": dbus.Array([], signature="s")}
        meta = dbus.Dictionary({"mpris:trackid": dbus.ObjectPath("/org/mpris/MediaPlayer2/track/1"),
                                "xesam:title": dbus.String(title), "xesam:artist": dbus.Array([artist], signature="s"),
                                "mpris:length": dbus.Int64(3 * 3600 * 1000000)}, signature="sv")
        self.props[MPP] = {"PlaybackStatus": dbus.String("Playing"), "Metadata": meta, "Position": dbus.Int64(42 * 1000000),
                           "Rate": dbus.Double(1.0), "MinimumRate": dbus.Double(1.0), "MaximumRate": dbus.Double(1.0),
                           "Volume": dbus.Double(1.0), "LoopStatus": dbus.String("None"), "Shuffle": False,
                           "CanGoNext": True, "CanGoPrevious": True, "CanPlay": True, "CanPause": True, "CanSeek": True,
                           "CanControl": True}

    @dbus.service.method(MPP)
    def Play(self):
        say("player Play")

    @dbus.service.method(MPP)
    def Pause(self):
        say("player Pause")

    @dbus.service.method(MPP)
    def PlayPause(self):
        say("player PlayPause")

    @dbus.service.method(MPP)
    def Next(self):
        say("player Next")

    @dbus.service.method(MPP)
    def Previous(self):
        say("player Previous")

    @dbus.service.method(MPP)
    def Stop(self):
        say("player Stop")

    @dbus.service.method(MPP, in_signature="x")
    def Seek(self, offset):
        say("player seek", offset)

    @dbus.service.method(MP)
    def Raise(self):
        say("player raise")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--display", action="append", default=[], help="NAME:LABEL:INTERNAL(0|1):PERCENT")
    ap.add_argument("--player", action="append", default=[], help="IDENTITY:TITLE:ARTIST")
    ap.add_argument("--lag", type=int, default=120, help="ms a display takes to answer")
    a = ap.parse_args()
    addr = os.environ.get("DBUS_SESSION_BUS_ADDRESS", "")
    if not os.environ.get("ATOM_NESTED") or not addr or addr.startswith("unix:path=/run/user/"):
        sys.exit("fake-services: not the nested session bus (%s): refusing" % addr)
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SessionBus()
    keep = []
    if a.display:
        specs = [d.split(":") for d in a.display]
        root = Root(bus, [s[0] for s in specs])
        keep.append(root)
        for name, label, internal, pct in specs:
            keep.append(Display(bus, root, name, label, internal == "1", int(pct), a.lag))
        keep.append(dbus.service.BusName(BR, bus))
        say("brightness up", [s[0] for s in specs])
    for i, p in enumerate(a.player):
        identity, title, artist = (p.split(":") + ["", ""])[:3]
        conn = dbus.bus.BusConnection(addr)          # one connection per player: each owns its own name
        keep.append(Player(conn, identity, title, artist))
        keep.append(dbus.service.BusName(f"{MP}.{identity.lower()}.instance{i + 1}", conn))
        say("player up", identity, title)
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
