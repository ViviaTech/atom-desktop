#!/usr/bin/env python3
"""Atom's display watcher: when screens are plugged in, unplugged, moved or rescaled, it runs
`rice.py screens-changed`, so every screen gets the whole rice (atom/reconcile.py) and an odd arrangement is
offered a fix.

It sleeps until something happens: KWin rewrites ~/.config/kwinoutputconfig.json whenever the output
configuration changes, and udev reports DRM hotplugs (udevadm monitor). Events come in bursts (a monitor
waking sends several), so it waits until things have been quiet for SETTLE seconds, and never runs two
reconciles at once (a change during one queues one more). It also runs once at the start of the session,
after plasmashell is up (the screens may differ from the last session's).

The system's text size counts too (Settings > Fonts): Atom's surfaces grow with it (atom/displays.py text_scale), so a new
one is a change like a screen's.

It also keeps the battery saver and TV focus mode honest (bin/battery-saver.py sync, bin/tv-focus.py sync):
it watches UPower's OnBattery, so the saver ends the moment the charger comes back, and runs both syncs after
each reconcile (a refresh-rate restore that waited for the laptop screen, lid closed, or recovering desk
displays if the TV disconnects during TV focus mode) and at the session start.

It sees plasmashell come and go: one that crashes twice just after its start, with add-ons of the user's on, gets them held
(atom/addons/guard.py).

What changes by itself with the hours (the next wallpaper, the looks of day and night: atom/turns.py) is done from here: at the
session's start, when something is due, when the settings change and when the computer wakes up.

And it has Atom's compiled parts built again when a system update outgrew them (rice.py builds tend, atom/builds.py): at
the session's start and when KWin's program changes on disk, or when the live glass kept itself off after crashes.

Unit: systemd/atom-plasma-displayd.service. Log: journalctl --user -u atom-plasma-displayd.
"""
import hashlib
import json
import os
import shutil
import signal
import subprocess
import sys
from pathlib import Path

from gi.repository import Gio, GLib

ROOT = Path(__file__).resolve().parent.parent      # (bin/..)
sys.path.insert(0, str(ROOT))
from atom import turns, util  # noqa: E402
from atom.addons.guard import Guard  # noqa: E402
from atom.displays import text_scale  # noqa: E402

CONFIG = Path.home() / ".config/kwinoutputconfig.json"
FONTS = Path.home() / ".config/kdeglobals"
GLASS_GUARD = Path.home() / ".local/state/rice/glass-guard.json"     # (pkg/atom-glass/src/guard.h)
WROTE = (Gio.FileMonitorEvent.CHANGES_DONE_HINT, Gio.FileMonitorEvent.RENAMED, Gio.FileMonitorEvent.MOVED_IN,
         Gio.FileMonitorEvent.CREATED)
SETTLE = 2.5            # seconds of quiet before reconciling
START_WAIT = 90         # seconds to wait for plasmashell at the start
STUCK = 240             # seconds a reconcile may take: it holds the lock every re-theme waits for
DPMS_POLL = 2           # gentle fallback interval (s) for DRM DPMS state transitions


def _drm_edid_hashes(drm_root=Path("/sys/class/drm")):
    """{connector_name: short_sha1} of connected DRM outputs' raw EDIDs, to catch monitor swaps on the same port."""
    out = {}
    root = Path(drm_root)
    if not root.is_dir():
        return out
    for c in sorted(root.glob("card*-*")):
        try:
            if (c / "status").read_text().strip() != "connected":
                continue
            raw = (c / "edid").read_bytes()
        except OSError:
            continue
        if raw:
            name = c.name.split("-", 1)[1]
            out[name] = hashlib.sha1(raw).hexdigest()[:12]
    return out


def topology_fingerprint(kscreen, edids=None):
    """Normalized snapshot of active displays from `kscreen-doctor -j` JSON.
    DPMS-only sleep/wake events leave this identical, letting displayd skip an unnecessary reconcile."""
    if not isinstance(kscreen, dict):
        return None
    edid_map = edids if isinstance(edids, dict) else {}
    items = []
    for o in kscreen.get("outputs", []):
        if not isinstance(o, dict) or not o.get("connected", True) or not o.get("enabled"):
            continue
        name = str(o.get("name") or "")
        mode = next((m for m in o.get("modes", []) if m.get("id") == o.get("currentModeId")), None) or {}
        size = mode.get("size") or o.get("size") or {}
        pos = o.get("pos") or {}
        mm = o.get("sizeMM") or {}
        items.append((
            name,
            True,
            int(size.get("width") or 0),
            int(size.get("height") or 0),
            round(float(mode.get("refreshRate") or 0), 2),
            round(float(o.get("scale") or 1), 4),
            int(pos.get("x") or 0),
            int(pos.get("y") or 0),
            int(o.get("rotation") or 1),
            int(o.get("priority") or 0),
            int(o.get("replicationSource") or 0),
            bool(o.get("hdr") or o.get("hdrEnabled")),
            bool(o.get("wcg")),
            int(mm.get("width") or 0),
            int(mm.get("height") or 0),
            str(edid_map.get(name, "")),
        ))
    return tuple(sorted(items))


def probe_fingerprint():
    """Current active display topology fingerprint from `kscreen-doctor -j`, or None if unavailable."""
    try:
        r = subprocess.run(["kscreen-doctor", "-j"], capture_output=True, text=True, timeout=10, check=False)
        if r.returncode != 0:
            return None
        return topology_fingerprint(json.loads(r.stdout), edids=_drm_edid_hashes())
    except (OSError, subprocess.SubprocessError, ValueError):
        return None


def screens_off(conns=None):
    """True iff connected DRM outputs exist and every connected output has DPMS 'Off'."""
    paths = sorted(Path("/sys/class/drm").glob("card*-*")) if conns is None else [Path(c) for c in conns]
    states = []
    for c in paths:
        try:
            if (c / "status").read_text().strip() == "connected":
                states.append((c / "dpms").read_text().strip())
        except OSError:
            continue
    return bool(states) and all(st == "Off" for st in states)


class Watcher:
    def __init__(self):
        self.timer = 0
        self.running = None
        self.stuck = 0
        self.again = False
        self.force_reconcile = False
        self.last_topology = None
        self.pending_topology = None
        self.session_bus = None
        self.last_screens_off = None
        self.loop = GLib.MainLoop()

    def poke(self, why, force=False):
        print("change:", why, flush=True)
        if force:
            self.force_reconcile = True
        if self.timer:
            GLib.source_remove(self.timer)
        self.timer = GLib.timeout_add(int(SETTLE * 1000), self.fire)

    def fire(self):
        self.timer = 0
        if self.running:            # (cleared by done(): polling it here would take its end from GLib)
            self.again = True
            return False
        force = self.force_reconcile
        self.force_reconcile = False
        fp = probe_fingerprint()
        if not force and fp is not None and fp == self.last_topology:
            print("topology unchanged: skipping reconcile", flush=True)
            self.saver("topology unchanged")
            self.tv_focus("topology unchanged")
            return False
        self.pending_topology = fp
        print("reconciling", flush=True)
        self.running = subprocess.Popen([sys.executable, str(ROOT / "rice.py"), "screens-changed"],
                                        start_new_session=True)
        GLib.child_watch_add(GLib.PRIORITY_DEFAULT, self.running.pid, self.done)
        self.stuck = GLib.timeout_add_seconds(STUCK, self.give_up, self.running.pid)
        return False

    def give_up(self, pid):
        """Still running after STUCK seconds: something it asked never answered. End it and what it started, so the
        lock is free again; done() goes on from there."""
        self.stuck = 0
        print(f"reconcile still busy after {STUCK} s: ended", flush=True)
        try:
            os.killpg(pid, signal.SIGKILL)      # (its own session: the group is the reconcile's, never this one's)
        except ProcessLookupError:
            pass
        return False

    def done(self, pid, status):
        self.running = None
        if self.stuck:
            GLib.source_remove(self.stuck)
            self.stuck = 0
        if status == 0 and not self.again and self.pending_topology is not None:
            self.last_topology = self.pending_topology
        else:
            self.last_topology = None
        self.pending_topology = None
        print("reconciled" if status == 0 else f"reconcile failed ({status})", flush=True)
        self.saver("after reconcile")
        self.tv_focus("after reconcile")
        if self.again:
            self.again = False
            self.poke("changes during the last run")

    # ------------------------------------------------------------ screen power state (Atom Bus)
    def _session_bus(self):
        if self.session_bus is None:
            try:
                self.session_bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
            except GLib.Error:
                return None
        return self.session_bus

    def post_screens_off(self, off):
        """Tell plasmashell's /Atom Bus whether every screen is off, without blocking the main loop."""
        bus = self._session_bus()
        if bus is None:
            return
        bus.call(
            "org.kde.plasmashell",
            "/Atom",
            "org.viviatech.Atom",
            "Post",
            GLib.Variant("(ss)", ("screens", json.dumps({"off": bool(off)}))),
            None,
            Gio.DBusCallFlags.NONE,
            2000,
            None,
            self._screens_posted,
            bool(off),
        )

    def _screens_posted(self, bus, res, off):
        try:
            bus.call_finish(res)
        except GLib.Error:
            if self.last_screens_off == off:        # (/Atom not registered yet: retry on next event/tick)
                self.last_screens_off = None

    def check_screens_off(self, force=False):
        off = screens_off()
        if force or off != self.last_screens_off:
            self.last_screens_off = off
            self.post_screens_off(off)
        return off

    def _poll_screens_off(self):
        self.check_screens_off()
        return True

    def watch_dpms(self):
        GLib.timeout_add_seconds(DPMS_POLL, self._poll_screens_off)

    # ------------------------------------------------------------ sources
    def _config_changed(self):
        self.check_screens_off()
        self.poke("kwinoutputconfig.json")

    def watch_config(self):
        self.monitor = Gio.File.new_for_path(str(CONFIG)).monitor_file(Gio.FileMonitorFlags.WATCH_MOVES, None)
        self.monitor.connect("changed", lambda m, f, o, ev: ev in WROTE and self._config_changed())

    def watch_text(self):
        self.text = text_scale(FONTS)
        self.fonts = Gio.File.new_for_path(str(FONTS)).monitor_file(Gio.FileMonitorFlags.WATCH_MOVES, None)
        self.fonts.connect("changed", lambda m, f, o, ev: ev in WROTE and self.text_changed())

    def text_changed(self):
        now = text_scale(FONTS)         # (KDE rewrites the file for every colour scheme too)
        if now != self.text:
            self.text = now
            self.poke(f"text size x{now:g}", force=True)

    def watch_udev(self):
        self.udev = subprocess.Popen(["udevadm", "monitor", "--udev", "--subsystem-match=drm"],
                                     stdout=subprocess.PIPE, text=True, bufsize=1)
        GLib.io_add_watch(self.udev.stdout, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, self.udev_line)

    def udev_line(self, src, cond):
        if cond & GLib.IO_HUP:
            print("udevadm monitor ended", flush=True)
            self.loop.quit()        # systemd restarts the service
            return False
        line = src.readline()
        if " change " in line or " add " in line or " remove " in line:
            self.check_screens_off()
            self.poke("udev " + line.split()[-2] if len(line.split()) > 1 else "udev")
        return True

    # ------------------------------------------------------------ Atom's compiled parts
    def watch_builds(self):
        """A system update put another KWin there; the live glass kept itself off."""
        self.kwin = shutil.which("kwin_wayland")
        self.build_timer = 0
        self.build_monitors = []
        for path, changed in ((self.kwin, self.kwin_changed), (GLASS_GUARD, self.guard_changed)):
            if path:
                m = Gio.File.new_for_path(str(path)).monitor_file(Gio.FileMonitorFlags.WATCH_MOVES, None)
                m.connect("changed", lambda m, f, o, ev, changed=changed: ev in WROTE and changed())
                self.build_monitors.append(m)

    def kwin_changed(self):
        if not self.build_timer:            # (a package replaces it in several steps)
            self.build_timer = GLib.timeout_add_seconds(5, self.updated)

    def updated(self):
        """Another Plasma: its lock screen is tried with Atom's part again too (atom/lock.py)."""
        self.builds("KWin changed", "--wait")
        p = subprocess.Popen([sys.executable, str(ROOT / "rice.py"), "lockscreen", "sync"])
        GLib.child_watch_add(GLib.PRIORITY_DEFAULT, p.pid, lambda pid, status: None)
        return False

    def guard_changed(self):
        try:
            off = json.loads(GLASS_GUARD.read_text()).get("off")
        except (OSError, ValueError, AttributeError):
            off = 0
        if off:
            self.builds("the live glass kept itself off")

    def builds(self, why, *args):
        """rice.py builds tend, in the background (one at a time: it has its own lock)."""
        self.build_timer = 0
        print("builds:", why, flush=True)
        p = subprocess.Popen([sys.executable, str(ROOT / "rice.py"), "builds", "tend", *args])
        GLib.child_watch_add(GLib.PRIORITY_DEFAULT, p.pid, lambda pid, status: None)     # (reaped, no zombie)
        return False

    # ------------------------------------------------------------ the shell, and what people added to it
    def watch_shell(self):
        self.guard = Guard()

        def ended(life):
            if self.guard.ended(life):
                print("the shell crashed twice just after its start: its add-ons are held", flush=True)
                p = subprocess.Popen([sys.executable, str(ROOT / "rice.py"), "addon", "hold"])
                GLib.child_watch_add(GLib.PRIORITY_DEFAULT, p.pid, lambda pid, status: None)
            return False
        def appeared(*_):
            self.guard.starts()
            self.check_screens_off(force=True)

        self.shell = Gio.bus_watch_name(Gio.BusType.SESSION, "org.kde.plasmashell", Gio.BusNameWatcherFlags.NONE,
                                        appeared, lambda *_: GLib.timeout_add(1500, ended, self.guard.gone()))

    # ------------------------------------------------------------ what changes with the hours
    def watch_hours(self):
        self.hour = 0
        self.settings = Gio.File.new_for_path(str(util.SETTINGS)).monitor_file(Gio.FileMonitorFlags.WATCH_MOVES, None)
        self.settings.connect("changed", lambda m, f, o, ev: ev in WROTE and self.look_again(4))
        try:
            self.wakes = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)

            def on_sleep(c, s, p, i, n, v):
                self.check_screens_off()
                if not v.unpack()[0]:
                    self.look_again(6)

            self.wakes.signal_subscribe("org.freedesktop.login1", "org.freedesktop.login1.Manager", "PrepareForSleep", "/org/freedesktop/login1", None,
                                        Gio.DBusSignalFlags.NONE, on_sleep)
        except GLib.Error as e:
            print("waking up isn't noticed:", e.message, flush=True)

    def look_again(self, seconds, *args):
        """What's due, that many seconds from now (nothing, where nothing changes by itself)."""
        if self.hour:
            GLib.source_remove(self.hour)
        self.hour = GLib.timeout_add_seconds(seconds, self.hours, *args)

    def hours(self, *args):
        self.hour = 0
        try:
            if not turns.wants():
                return False
        except Exception as e:              # (half a settings.json: its next write asks again)
            print("hours:", e, flush=True)
            return False
        p = subprocess.Popen([sys.executable, str(ROOT / "rice.py"), "turns", *args], stdout=subprocess.PIPE, text=True)

        def done(pid, status):
            said = p.stdout.read().split()
            p.stdout.close()
            self.look_again(int(said[-1]) if status == 0 and said and said[-1].isdigit() and int(said[-1]) else turns.LONGEST)
        GLib.child_watch_add(GLib.PRIORITY_DEFAULT, p.pid, done)
        return False

    # ------------------------------------------------------------ the battery saver & TV focus
    def saver(self, why):
        """battery-saver.py sync, in the background (it takes its own lock; a no-op unless there is work)."""
        print("battery saver sync:", why, flush=True)
        p = subprocess.Popen([sys.executable, str(ROOT / "bin/battery-saver.py"), "sync"])
        GLib.child_watch_add(GLib.PRIORITY_DEFAULT, p.pid, lambda pid, status: None)     # (reaped, no zombie)

    def tv_focus(self, why):
        """tv-focus.py sync, in the background (recovers desk displays if the TV disconnects while active)."""
        print("tv focus sync:", why, flush=True)
        p = subprocess.Popen([sys.executable, str(ROOT / "bin/tv-focus.py"), "sync"])
        GLib.child_watch_add(GLib.PRIORITY_DEFAULT, p.pid, lambda pid, status: None)     # (reaped, no zombie)

    def watch_power(self):
        try:
            bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        except GLib.Error as e:
            print("no system bus, battery saver not watched:", e.message, flush=True)
            return
        self.power_bus = bus        # (kept: the subscription lives as long as the connection)

        def changed(conn, sender, path, iface, signal, params):
            name, props, _ = params.unpack()
            if name == "org.freedesktop.UPower" and "OnBattery" in props:
                self.saver("on battery" if props["OnBattery"] else "charger in")
        bus.signal_subscribe("org.freedesktop.UPower", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                             "/org/freedesktop/UPower", None, Gio.DBusSignalFlags.NONE, changed)

    def at_start(self, waited=0):
        """Once plasmashell answers on D-Bus: the first reconcile of the session."""
        r = subprocess.run(["qdbus6", "org.kde.plasmashell", "/PlasmaShell"], capture_output=True)
        if r.returncode == 0 or waited >= START_WAIT:
            self.check_screens_off(force=True)
            self.poke("session start", force=True)
            self.builds("session start")
            self.look_again(15, "login")
            return False
        GLib.timeout_add_seconds(3, self.at_start, waited + 3)
        return False

    def run(self):
        self.watch_config()
        self.watch_text()
        self.watch_udev()
        self.watch_dpms()
        self.watch_power()
        self.watch_builds()
        self.watch_shell()
        self.watch_hours()
        self.at_start()
        self.loop.run()
        if self.udev.poll() is None:
            self.udev.terminate()


if __name__ == "__main__":
    Watcher().run()
