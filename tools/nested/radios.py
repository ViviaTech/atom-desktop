#!/usr/bin/env python3
"""A stand-in NetworkManager and BlueZ for a nested session, on a system bus of its own (never this machine's: it refuses),
so a test can really join a network and pair a device.

    radios.py [--cable] [--vpn] [--bare] [--off] [--silent]      (DBUS_SYSTEM_BUS_ADDRESS: the nested one)

Wi-Fi: "Home-5G" (saved, connected), "Praia Hotel" (open), "Casa da Ana" (its password is "letmein22"), "Library" (WPA3, same
password), "Campus" (a company network: it needs more than a password) and a hidden one, "Attic" ("letmein22"). A wrong
password asks an agent again, as NetworkManager does, and with none there gives up. --cable: a wired connection too, the one in use first. --vpn: two
VPNs, "Work" and "Lisbon". --bare: no saved network, nothing paired. --off: both radios off.
Bluetooth: "WH-1000XM5" and "Xbox Wireless Controller" (paired), "LED_BLE_E095" (connected, never paired); searching finds
"Pixel Buds" (pairs) and "Old Speaker" (doesn't answer).
--silent: the headphones are connected without their sound (only the low-energy half of the two), till that is connected too.
Every call that changes something is printed ("radio join 'Casa da Ana' wrong password").
"""
import argparse
import os
import sys
import uuid

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

if "atom-nested" not in os.environ.get("DBUS_SYSTEM_BUS_ADDRESS", ""):
    sys.exit("radios.py: only on a nested session's own system bus")
PROPS, OM = "org.freedesktop.DBus.Properties", "org.freedesktop.DBus.ObjectManager"
NM = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"
NONE = dbus.ObjectPath("/")
PASSWORD = "letmein22"
U, Y, X, P = dbus.UInt32, dbus.Byte, dbus.Int64, dbus.ObjectPath


def paths(xs):
    return dbus.Array([P(x) for x in xs], signature="o")


def ssid(s):
    return dbus.ByteArray(s.encode())


def say(*a):
    print("radio", *a, flush=True)


def later(ms, fn, *a):
    GLib.timeout_add(ms, lambda: (fn(*a), False)[1])


class Thing(dbus.service.Object):
    """An object with properties, told about when they change."""

    def __init__(self, bus, path, props):
        super().__init__(bus, path)
        self.path, self.props = path, props

    @dbus.service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, iface, name):
        try:
            return self.props[iface][name]
        except KeyError:
            raise dbus.DBusException(f"no {iface}.{name}", name="org.freedesktop.DBus.Error.UnknownProperty") from None

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, iface):
        return dbus.Dictionary(self.props.get(iface, {}), signature="sv")

    @dbus.service.method(PROPS, in_signature="ssv")
    def Set(self, iface, name, value):
        say("set", name, value)
        self.wanted(iface, name, value)

    def wanted(self, iface, name, value):
        self.put(iface, **{name: value})

    def put(self, iface, **changed):
        self.props.setdefault(iface, {}).update(changed)
        self.PropertiesChanged(iface, dbus.Dictionary(changed, signature="sv"), dbus.Array([], signature="s"))

    @dbus.service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, iface, changed, gone):
        pass


class Manager(dbus.service.Object):
    """An ObjectManager: what's there, and what comes and goes."""

    def __init__(self, bus, path):
        super().__init__(bus, path)
        self.things = {}

    @dbus.service.method(OM, out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        return dbus.Dictionary({P(p): self.all(t) for p, t in self.things.items()}, signature="oa{sa{sv}}")

    @staticmethod
    def all(t):
        return dbus.Dictionary({i: dbus.Dictionary(v, signature="sv") for i, v in t.props.items()}, signature="sa{sv}")

    def add(self, t, quiet=False):
        self.things[t.path] = t
        if not quiet:
            self.InterfacesAdded(P(t.path), self.all(t))
        return t

    def drop(self, t):
        self.things.pop(t.path, None)
        self.InterfacesRemoved(P(t.path), dbus.Array(list(t.props), signature="s"))
        t.remove_from_connection()

    @dbus.service.signal(OM, signature="oa{sa{sv}}")
    def InterfacesAdded(self, path, ifaces):
        pass

    @dbus.service.signal(OM, signature="oas")
    def InterfacesRemoved(self, path, ifaces):
        pass


# --------------------------------------------------------------------------------------------- NetworkManager
class Saved(Thing):
    """A saved connection."""
    I = NM + ".Settings.Connection"

    def __init__(self, net, settings):
        net.n += 1
        super().__init__(net.bus, f"{ROOT}/Settings/{net.n}", {self.I: {"Unsaved": False, "Flags": U(0), "Filename": ""}})
        self.net, self.settings = net, settings
        settings["connection"].setdefault("uuid", str(uuid.uuid4()))
        self.id = str(settings["connection"]["id"])
        self.type = str(settings["connection"]["type"])
        raw = settings.get("802-11-wireless", {}).get("ssid")
        self.ssid = bytes(bytearray(raw)).decode() if raw is not None else ""

    @dbus.service.method(NM + ".Settings.Connection", out_signature="a{sa{sv}}")
    def GetSettings(self):
        out = {k: dbus.Dictionary({a: b for a, b in v.items() if a not in ("psk", "wep-key0")}, signature="sv") for k, v in self.settings.items()}
        return dbus.Dictionary(out, signature="sa{sv}")

    @dbus.service.method(NM + ".Settings.Connection", in_signature="s", out_signature="a{sa{sv}}")
    def GetSecrets(self, name):
        return dbus.Dictionary({}, signature="sa{sv}")

    @dbus.service.method(NM + ".Settings.Connection", in_signature="a{sa{sv}}")
    def Update(self, settings):
        self.settings = settings
        self.Updated()

    @dbus.service.method(NM + ".Settings.Connection")
    def Delete(self):
        say("forget", repr(self.id))
        self.net.forget(self)

    @dbus.service.signal(NM + ".Settings.Connection", signature="")
    def Updated(self):
        pass

    @dbus.service.signal(NM + ".Settings.Connection", signature="")
    def Removed(self):
        pass


class Settings(Thing):
    I = NM + ".Settings"

    def __init__(self, net):
        super().__init__(net.bus, ROOT + "/Settings", {self.I: {"Connections": paths([]), "Hostname": "atom-nested", "CanModify": True}})
        self.net = net

    @dbus.service.method(NM + ".Settings", out_signature="ao")
    def ListConnections(self):
        return paths(c.path for c in self.net.saved)

    @dbus.service.method(NM + ".Settings", in_signature="s", out_signature="o")
    def GetConnectionByUuid(self, u):
        for c in self.net.saved:
            if str(c.settings["connection"]["uuid"]) == u:
                return P(c.path)
        raise dbus.DBusException("no such connection", name=NM + ".Settings.InvalidConnection")

    @dbus.service.method(NM + ".Settings", in_signature="a{sa{sv}}", out_signature="o")
    def AddConnection(self, settings):
        return P(self.net.save(settings).path)

    @dbus.service.method(NM + ".Settings", in_signature="as")
    def LoadConnections(self, names):
        pass

    @dbus.service.signal(NM + ".Settings", signature="o")
    def NewConnection(self, path):
        pass

    @dbus.service.signal(NM + ".Settings", signature="o")
    def ConnectionRemoved(self, path):
        pass


class Active(Thing):
    """A connection in use, or on its way."""
    I = NM + ".Connection.Active"

    def __init__(self, net, saved, dev, spec, state):
        net.n += 1
        vpn = saved.type in ("vpn", "wireguard")
        super().__init__(net.bus, f"{ROOT}/ActiveConnection/{net.n}", {self.I: {
            "Connection": P(saved.path), "SpecificObject": P(spec), "Id": saved.id, "Uuid": str(saved.settings["connection"]["uuid"]),
            "Type": saved.type, "Devices": paths([dev.path] if dev else []), "State": U(state), "StateFlags": U(0),
            "Default": state == 2 and not vpn, "Default6": False, "Ip4Config": NONE, "Dhcp4Config": NONE, "Ip6Config": NONE,
            "Dhcp6Config": NONE, "Vpn": saved.type == "vpn", "Master": NONE, "Controller": NONE},
            **({NM + ".VPN.Connection": {"VpnState": U(5), "Banner": ""}} if saved.type == "vpn" else {})})
        self.saved, self.dev, self.spec = saved, dev, spec

    def state(self, st, why=0):
        self.put(self.I, State=U(st), Default=st == 2)
        self.StateChanged(U(st), U(why))

    @dbus.service.signal(NM + ".Connection.Active", signature="uu")
    def StateChanged(self, state, reason):
        pass


class Device(Thing):
    I = NM + ".Device"

    def __init__(self, net, name, kind):
        net.n += 1
        more = {NM + ".Device.Wireless": {
            "HwAddress": "02:00:00:00:00:01", "PermHwAddress": "02:00:00:00:00:01", "Mode": U(2), "Bitrate": U(866000),
            "AccessPoints": paths([]), "ActiveAccessPoint": NONE, "WirelessCapabilities": U(0x1 | 0x2 | 0x4 | 0x8 | 0x10 | 0x20 | 0x40 | 0x200 | 0x400),
            "LastScan": X(1000)}} if kind == 2 else {NM + ".Device.Wired": {
                "HwAddress": "02:00:00:00:00:02", "PermHwAddress": "02:00:00:00:00:02", "Speed": U(1000), "S390Subchannels": dbus.Array([], signature="s"), "Carrier": True}}
        super().__init__(net.bus, f"{ROOT}/Devices/{net.n}", {self.I: {
            "Udi": f"/sys/devices/virtual/net/{name}", "Path": "", "Interface": name, "IpInterface": name, "Driver": "stand-in",
            "DriverVersion": "", "FirmwareVersion": "", "Capabilities": U(7), "Ip4Address": U(0), "State": U(30),
            "StateReason": dbus.Struct((U(30), U(0)), signature="uu"), "ActiveConnection": NONE, "Ip4Config": NONE, "Dhcp4Config": NONE,
            "Ip6Config": NONE, "Dhcp6Config": NONE, "Managed": True, "Autoconnect": True, "FirmwareMissing": False, "NmPluginMissing": False,
            "DeviceType": U(kind), "AvailableConnections": paths([]), "PhysicalPortId": "", "Mtu": U(1500), "Metered": U(4),
            "LldpNeighbors": dbus.Array([], signature="a{sv}"), "Real": True, "Ip4Connectivity": U(4), "Ip6Connectivity": U(1),
            "InterfaceFlags": U(0x10003), "HwAddress": "02:00:00:00:00:01", "Ports": paths([])}, **more})
        self.net, self.kind, self.name = net, kind, name

    def state(self, st, why=0):
        old = self.props[self.I]["State"]
        self.put(self.I, State=U(st), StateReason=dbus.Struct((U(st), U(why)), signature="uu"))
        self.StateChanged(U(st), old, U(why))

    @dbus.service.method(NM + ".Device")
    def Disconnect(self):
        self.net.stop(self.net.on(self))

    @dbus.service.signal(NM + ".Device", signature="uuu")
    def StateChanged(self, new, old, why):
        pass

    @dbus.service.method(NM + ".Device.Wireless", out_signature="ao")
    def GetAccessPoints(self):
        return self.props[NM + ".Device.Wireless"]["AccessPoints"]

    @dbus.service.method(NM + ".Device.Wireless", out_signature="ao")
    def GetAllAccessPoints(self):
        return self.props[NM + ".Device.Wireless"]["AccessPoints"]

    @dbus.service.method(NM + ".Device.Wireless", in_signature="a{sv}")
    def RequestScan(self, options):
        self.net.scans += 1
        say("scan", self.net.scans)
        later(1500, lambda: self.put(NM + ".Device.Wireless", LastScan=X(1000 + 2000 * self.net.scans)))

    @dbus.service.signal(NM + ".Device.Wireless", signature="o")
    def AccessPointAdded(self, path):
        pass

    @dbus.service.signal(NM + ".Device.Wireless", signature="o")
    def AccessPointRemoved(self, path):
        pass


class Point(Thing):
    """A network in the air. `rsn`: its key management (0: open)."""
    I = NM + ".AccessPoint"

    def __init__(self, net, name, strength, rsn):
        net.n += 1
        super().__init__(net.bus, f"{ROOT}/AccessPoint/{net.n}", {self.I: {
            "Flags": U(1 if rsn else 0), "WpaFlags": U(0), "RsnFlags": U(0x88 | rsn if rsn else 0), "Ssid": ssid(name), "Frequency": U(5180),
            "HwAddress": f"02:00:00:00:01:{net.n:02x}", "Mode": U(2), "MaxBitrate": U(540000), "Strength": Y(strength), "LastSeen": dbus.Int32(900)}})
        self.name, self.rsn = name, rsn


class Network(Thing):
    """NetworkManager itself."""
    I = NM

    def __init__(self, bus, root, opt):
        self.bus, self.root, self.n, self.scans = bus, root, 0, 0
        self.saved, self.actives, self.asked = [], [], False
        super().__init__(bus, ROOT, {NM: {
            "Version": "1.50.0", "VersionInfo": dbus.Array([U(0x013200)], signature="u"), "State": U(70), "Startup": False, "NetworkingEnabled": True,
            "WirelessEnabled": not opt.off, "WirelessHardwareEnabled": True, "WwanEnabled": False, "WwanHardwareEnabled": True, "WimaxEnabled": False,
            "WimaxHardwareEnabled": False, "RadioFlags": U(3), "Connectivity": U(4), "ConnectivityCheckAvailable": False, "ConnectivityCheckEnabled": False,
            "ConnectivityCheckUri": "", "PrimaryConnection": NONE, "PrimaryConnectionType": "", "ActivatingConnection": NONE, "Metered": U(4),
            "ActiveConnections": paths([]), "Devices": paths([]), "AllDevices": paths([]), "Capabilities": dbus.Array([], signature="u"),
            "GlobalDnsConfiguration": dbus.Dictionary({}, signature="sv"), "Checkpoints": paths([])}})
        self.settings = Settings(self)
        self.wlan, self.eth = Device(self, "wlan0", 2), Device(self, "eth0", 1) if opt.cable else None
        self.devices = ([self.eth] if self.eth else []) + [self.wlan]
        for t in [self, self.settings] + self.devices:
            root.add(t, quiet=True)
        self.props[NM].update(Devices=paths(d.path for d in self.devices), AllDevices=paths(d.path for d in self.devices))
        self.air = []
        for a in (("Home-5G", 82, 0x100), ("Praia Hotel", 64, 0), ("Casa da Ana", 55, 0x100), ("Library", 48, 0x400), ("Campus", 30, 0x200)):
            self.air.append(root.add(Point(self, *a), quiet=True))
        if not opt.off:
            self.wlan.props[NM + ".Device.Wireless"]["AccessPoints"] = paths(a.path for a in self.air)
        if opt.vpn:
            for name in ("Work", "Lisbon"):
                self.save({"connection": {"id": name, "type": "wireguard", "interface-name": "wg-" + name.lower()}, "wireguard": {}}, quiet=True)
        if self.eth:
            self.up(self.save({"connection": {"id": "Wired connection 1", "type": "802-3-ethernet"}, "802-3-ethernet": {}}, quiet=True), self.eth, "/")
        if not opt.bare:
            home = self.save(self.wifi("Home-5G", "wpa-psk"), quiet=True)
            if not opt.off:
                self.up(home, self.wlan, self.air[0].path)

    @staticmethod
    def wifi(name, key=""):
        s = {"connection": {"id": name, "type": "802-11-wireless"}, "802-11-wireless": {"ssid": ssid(name), "mode": "infrastructure"}}
        if key:
            s["802-11-wireless"]["security"] = "802-11-wireless-security"
            s["802-11-wireless-security"] = {"key-mgmt": key, "psk": PASSWORD}
        return s

    # -- what's saved
    def save(self, settings, quiet=False):
        c = self.root.add(Saved(self, settings), quiet)
        self.saved.append(c)
        if not quiet:           # (before the devices say they could use it: Plasma's list links the two then)
            self.settings.NewConnection(P(c.path))
        self.tell(quiet)
        return c

    def forget(self, c):
        for a in [a for a in self.actives if a.saved is c]:
            self.stop(a)
        if c in self.saved:
            self.saved.remove(c)
            c.Removed()
            self.settings.ConnectionRemoved(P(c.path))
            self.root.drop(c)
            self.tell()

    def tell(self, quiet=False):
        """The lists others read, as they are now."""
        def put(t, iface, **kw):
            if quiet:
                t.props[iface].update(kw)
            else:
                t.put(iface, **kw)
        put(self.settings, Settings.I, Connections=paths(c.path for c in self.saved))
        first = next((a for a in self.actives if a.dev is not None and a.props[Active.I]["State"] == 2), None)
        put(self, NM, ActiveConnections=paths(a.path for a in self.actives), PrimaryConnection=P(first.path) if first else NONE,
            PrimaryConnectionType=first.saved.type if first else "", State=U(70 if first else 20), Connectivity=U(4 if first else 1))
        for d in self.devices:
            a = self.on(d)
            seen = [x.name for x in self.air] if self.props[NM]["WirelessEnabled"] else []
            fit = [c.path for c in self.saved if (c.ssid in seen if d.kind == 2 else c.type == "802-3-ethernet")]
            put(d, Device.I, ActiveConnection=P(a.path) if a else NONE, AvailableConnections=paths(fit))

    # -- what's in use
    def on(self, dev):
        return next((a for a in self.actives if dev is not None and a.dev is dev), None)

    def up(self, saved, dev, spec):
        """In use from the start."""
        a = self.root.add(Active(self, saved, dev, spec, 2), quiet=True)
        self.actives.append(a)
        if dev:
            dev.props[Device.I]["State"] = U(100)
            if dev.kind == 2:
                dev.props[NM + ".Device.Wireless"]["ActiveAccessPoint"] = P(spec)
        self.tell(quiet=True)

    def stop(self, a, why=39, st=30):
        if a is None or a not in self.actives:
            return
        self.actives.remove(a)
        a.state(4, why)
        if a.dev:
            if a.dev.kind == 2:
                a.dev.put(NM + ".Device.Wireless", ActiveAccessPoint=NONE)
            a.dev.state(st, why)
        self.tell()
        self.root.drop(a)

    def start(self, saved, dev, spec, right):
        self.stop(self.on(dev))
        a = self.root.add(Active(self, saved, dev, spec, 1))
        self.actives.append(a)
        if dev:
            dev.state(40)
            if dev.kind == 2 and spec != "/":
                dev.put(NM + ".Device.Wireless", ActiveAccessPoint=P(spec))
            later(300, dev.state, 50)
        self.tell()

        def end():
            if a not in self.actives:
                return
            if right:
                say("connected", repr(saved.id))
                if dev:
                    dev.state(100)
                a.state(2)
                self.tell()
            else:
                say("refused", repr(saved.id))
                dev.state(60, 7)
                later(700, lambda: (dev.state(120, 7), self.stop(a, 7)))
        later(1200, end)
        return a

    def pick(self, dev, spec, settings=None):
        """The device and the network a call means, when it leaves them out."""
        d = next((d for d in self.devices if d.path == dev), None)
        name = bytes(bytearray(settings.get("802-11-wireless", {}).get("ssid", b""))).decode() if settings else ""
        ap = next((a for a in self.air if a.path == spec or (spec == "/" and name and a.name == name)), None)
        return d or (self.wlan if name else None), ap, name or (ap.name if ap else "")

    @dbus.service.method(NM, in_signature="ooo", out_signature="o")
    def ActivateConnection(self, conn, dev, spec):
        c = next(c for c in self.saved if c.path == conn)
        say("use", repr(c.id))
        d, ap, _name = self.pick(dev, spec, c.settings)
        return P(self.start(c, None if c.type in ("wireguard", "vpn") else d, ap.path if ap else "/", True).path)

    def join(self, settings, dev, spec):
        settings = {str(k): dict(v) for k, v in settings.items()}
        d, ap, name = self.pick(dev, spec, settings)
        c = settings.setdefault("connection", {})
        c.setdefault("id", name)
        c.setdefault("type", "802-11-wireless")
        settings.setdefault("802-11-wireless", {}).setdefault("ssid", ssid(name))
        sec = settings.get("802-11-wireless-security", {})
        hidden = bool(settings["802-11-wireless"].get("hidden"))
        locked = ap.rsn if ap else 0x100
        right = (ap is not None or (hidden and name == "Attic")) and (not locked or str(sec.get("psk", "")) == PASSWORD)
        say("join", repr(name), "hidden" if hidden else "", str(sec.get("key-mgmt", "open")), "right" if right else "wrong password")
        saved = self.save(settings)
        return saved, self.start(saved, d, ap.path if ap else "/", right)

    @dbus.service.method(NM, in_signature="a{sa{sv}}oo", out_signature="oo")
    def AddAndActivateConnection(self, settings, dev, spec):
        c, a = self.join(settings, dev, spec)
        return P(c.path), P(a.path)

    @dbus.service.method(NM, in_signature="a{sa{sv}}ooa{sv}", out_signature="ooa{sv}")
    def AddAndActivateConnection2(self, settings, dev, spec, options):
        c, a = self.join(settings, dev, spec)
        return P(c.path), P(a.path), dbus.Dictionary({}, signature="sv")

    @dbus.service.method(NM, in_signature="o")
    def DeactivateConnection(self, path):
        a = next((a for a in self.actives if a.path == path), None)
        say("leave", repr(a.saved.id) if a else path)
        self.stop(a)

    @dbus.service.method(NM, in_signature="s", out_signature="o")
    def GetDeviceByIpIface(self, name):
        return P(next(d.path for d in self.devices if d.name == name))

    @dbus.service.method(NM, out_signature="ao")
    def GetDevices(self):
        return paths(d.path for d in self.devices)

    @dbus.service.method(NM, out_signature="ao")
    def GetAllDevices(self):
        return paths(d.path for d in self.devices)

    @dbus.service.method(NM, out_signature="a{ss}")
    def GetPermissions(self):
        p = ("enable-disable-network", "enable-disable-wifi", "enable-disable-wwan", "network-control", "wifi.scan", "settings.modify.own", "settings.modify.system")
        return dbus.Dictionary({f"{NM}.{x}": "yes" for x in p}, signature="ss")

    @dbus.service.method(NM, out_signature="u")
    def CheckConnectivity(self):
        return self.props[NM]["Connectivity"]

    @dbus.service.method(NM, out_signature="u")
    def state(self):
        return self.props[NM]["State"]

    @dbus.service.signal(NM, signature="u")
    def StateChanged(self, state):
        pass

    @dbus.service.signal(NM, signature="")
    def CheckPermissions(self):
        pass

    def wanted(self, iface, name, value):
        if name == "WirelessEnabled" and bool(value) != bool(self.props[NM]["WirelessEnabled"]):
            self.put(NM, WirelessEnabled=bool(value))
            if not value:
                self.stop(self.on(self.wlan), 0, 20)
            self.wlan.put(NM + ".Device.Wireless", AccessPoints=paths(a.path for a in self.air) if value else paths([]))
            for a in self.air:
                (self.wlan.AccessPointAdded if value else self.wlan.AccessPointRemoved)(P(a.path))
            self.wlan.state(30 if value else 20)
            self.tell()
        else:
            self.put(iface, **{name: value})


class Agents(dbus.service.Object):
    """Where a password dialog would register (KDE's does): nothing is ever asked of it here."""

    @dbus.service.method(NM + ".AgentManager", in_signature="s")
    def Register(self, name):
        say("agent", name)

    @dbus.service.method(NM + ".AgentManager", in_signature="su")
    def RegisterWithCapabilities(self, name, caps):
        say("agent", name)

    @dbus.service.method(NM + ".AgentManager")
    def Unregister(self):
        pass


# --------------------------------------------------------------------------------------------- BlueZ
ADAPTER, DEVICE, BATTERY, CLASSIC = "org.bluez.Adapter1", "org.bluez.Device1", "org.bluez.Battery1", "org.bluez.Bearer.BREDR1"
HCI = "/org/bluez/hci0"


class BtManager(dbus.service.Object):
    @dbus.service.method("org.bluez.AgentManager1", in_signature="os")
    def RegisterAgent(self, path, caps):
        say("bt agent", caps)

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o")
    def RequestDefaultAgent(self, path):
        pass

    @dbus.service.method("org.bluez.AgentManager1", in_signature="o")
    def UnregisterAgent(self, path):
        pass

    @dbus.service.method("org.bluez.ProfileManager1", in_signature="osa{sv}")
    def RegisterProfile(self, path, u, options):
        pass


class BtClassic(Thing):
    """The half of a device that carries its sound (a class of its own: it has a Connect too)."""

    @dbus.service.method(CLASSIC, async_callbacks=("done", "failed"))
    def Connect(self, done, failed):
        say("bt sound", repr(self.name))
        later(900, lambda: (self.put(CLASSIC, Connected=True), done()))


class BtDevice(BtClassic):
    def __init__(self, tooth, name, icon, klass, address, paired=False, connected=False, battery=None, answers=True, uuids=()):
        props = {DEVICE: {"Address": address, "AddressType": "public", "Name": name, "Alias": name, "Icon": icon, "Class": U(klass), "Appearance": dbus.UInt16(0),
                          "Paired": paired, "Bonded": paired, "Trusted": paired, "Blocked": False, "Connected": connected, "LegacyPairing": False,
                          "UUIDs": dbus.Array(uuids, signature="s"), "Adapter": P(HCI), "ServicesResolved": connected, "RSSI": dbus.Int16(-50)}}
        if uuids and paired:
            props[CLASSIC] = {"Connected": connected and not tooth.silent, "Paired": True, "Bonded": True, "Adapter": P(HCI)}
        if battery is not None and connected:
            props[BATTERY] = {"Percentage": Y(battery)}
        super().__init__(tooth.bus, f"{HCI}/dev_{address.replace(':', '_')}", props)
        self.tooth, self.name, self.answers = tooth, name, answers

    @dbus.service.method(DEVICE, async_callbacks=("done", "failed"))
    def Pair(self, done, failed):
        say("bt pair", repr(self.name))
        def end():
            if self.answers:
                self.put(DEVICE, Paired=True, Bonded=True)
                done()
            else:
                failed(dbus.DBusException("Page Timeout", name="org.bluez.Error.AuthenticationTimeout"))
        later(1200, end)

    @dbus.service.method(DEVICE, async_callbacks=("done", "failed"))
    def Connect(self, done, failed):
        say("bt connect", repr(self.name))
        def end():
            if self.answers:
                self.put(DEVICE, Connected=True, ServicesResolved=True)
                done()
            else:
                failed(dbus.DBusException("Host is down", name="org.bluez.Error.Failed"))
        later(900, end)

    @dbus.service.method(DEVICE)
    def Disconnect(self):
        say("bt disconnect", repr(self.name))
        later(300, lambda: self.put(DEVICE, Connected=False, ServicesResolved=False))

    @dbus.service.method(DEVICE)
    def CancelPairing(self):
        pass


class Tooth(Thing):
    """The Bluetooth adapter."""

    def __init__(self, bus, root, opt):
        self.bus, self.root, self.searching, self.silent = bus, root, False, opt.silent
        super().__init__(bus, HCI, {ADAPTER: {
            "Address": "02:00:00:00:02:00", "AddressType": "public", "Name": "atom-nested", "Alias": "atom-nested", "Class": U(0x6c010c), "Powered": not opt.off,
            "PowerState": "off" if opt.off else "on", "Discoverable": False, "DiscoverableTimeout": U(180), "Pairable": True, "PairableTimeout": U(0),
            "Discovering": False, "UUIDs": dbus.Array([], signature="s"), "Modalias": "usb:v1D6Bp0246d0552"}})
        root.add(self, quiet=True)
        if not opt.bare:
            audio = ["0000110b-0000-1000-8000-00805f9b34fb"]
            for a in ((("WH-1000XM5", "audio-headset", 0x240404, "02:00:00:00:03:01"), {"paired": True, "connected": not opt.off, "battery": 80, "uuids": audio}),
                      (("Xbox Wireless Controller", "input-gaming", 0x0508, "02:00:00:00:03:02"), {"paired": True}),
                      (("LED_BLE_E095", "", 0, "02:00:00:00:03:03"), {"connected": not opt.off})):
                root.add(BtDevice(self, *a[0], **a[1]), quiet=True)

    @dbus.service.method(ADAPTER)
    def StartDiscovery(self):
        say("bt search")
        self.searching = True
        self.put(ADAPTER, Discovering=True)
        if not any(getattr(t, "name", "") == "Pixel Buds" for t in self.root.things.values()):
            later(900, lambda: self.root.add(BtDevice(self, "Pixel Buds", "audio-headset", 0x240404, "02:00:00:00:03:04", uuids=["0000110b-0000-1000-8000-00805f9b34fb"])))
            later(1500, lambda: self.root.add(BtDevice(self, "Old Speaker", "audio-card", 0x240414, "02:00:00:00:03:05", answers=False)))
            later(1600, lambda: self.root.add(BtDevice(self, "02-00-00-00-03-06", "", 0, "02:00:00:00:03:06")))

    @dbus.service.method(ADAPTER)
    def StopDiscovery(self):
        say("bt search over")
        self.put(ADAPTER, Discovering=False)

    @dbus.service.method(ADAPTER, in_signature="a{sv}")
    def SetDiscoveryFilter(self, f):
        pass

    @dbus.service.method(ADAPTER, in_signature="o")
    def RemoveDevice(self, path):
        t = self.root.things.get(str(path))
        if t:
            say("bt forget", repr(t.name))
            self.root.drop(t)


def main():
    ap = argparse.ArgumentParser()
    for f in ("cable", "vpn", "bare", "off", "silent"):
        ap.add_argument("--" + f, action="store_true")
    opt = ap.parse_args()
    DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    keep = [dbus.service.BusName(NM, bus)]
    net = Network(bus, Manager(bus, "/org/freedesktop"), opt)
    keep += [Agents(bus, ROOT + "/AgentManager"), net]
    blue = Manager(bus, "/")
    m = BtManager(bus, "/org/bluez")
    m.path, m.props = "/org/bluez", {"org.bluez.AgentManager1": {}, "org.bluez.ProfileManager1": {}}
    blue.things["/org/bluez"] = m
    keep += [blue, Tooth(bus, blue, opt), dbus.service.BusName("org.bluez", bus)]
    say("up")
    GLib.MainLoop().run()


main()
