"""Shut down, restart and sleep that really happen.

KDE does the work (org.kde.Shutdown: apps are asked to close, then the session ends, then systemd-logind turns the PC off).
But any program can hold a "shutdown" block in logind (`systemd-inhibit` does by default), and KDE asks for the
power off only once the desktop is gone: logind refuses it, KDE's helper says nothing and stays, and the session waits
for that helper behind a black screen. The same for sleep: refused, and nothing says so. So:

  go(action)   what the power page runs. Another user's block (a system update) is named before anything closes; the
               user's own programs are about to be closed anyway. Sleep names what keeps the PC awake.
  finish()     run at every end of the session (atom-plasma-power.service), whoever asked for it, KDE's own prompt
               included. When KDE's helper was refused it asks again as soon as nothing blocks, closing what's left of the user's
               own after a while. If the PC can't be turned off, or nobody noted what was asked, the helper goes: that ends the
               session at the login screen, never at a black one.

What was asked is noted in $XDG_RUNTIME_DIR/atom-power.ini by the power page (`note`) and by KDE's prompt in Atom's look
(lnf/.../logout/Logout.qml). Everything here goes over D-Bus with busctl, so the tests put it on buses of their own."""
import configparser
import json
import os
import signal
import subprocess
import time
from collections import namedtuple

from . import util

NOTE = util.RUNTIME / "atom-power.ini"
LOGIND = ("--system", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager")
BUS = ("--user", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus")
SYSTEMD = ("--user", "org.freedesktop.systemd1", "/org/freedesktop/systemd1", "org.freedesktop.systemd1.Manager")
KDE = "org.kde.Shutdown"

ASK = {"logout": "logout", "reboot": "logoutAndReboot", "shutdown": "logoutAndShutdown"}      # org.kde.Shutdown's
END = {"reboot": ("CanReboot", "Reboot"), "shutdown": ("CanPowerOff", "PowerOff")}            # logind's
WORDS = {"sleep": "Sleep", "reboot": "Restart", "shutdown": "Shut down"}

SETTLE = 1.5        # KDE's helper leaves (a log out) or logind takes over within this, or it's stuck
CLOSE = 6           # the user's programs that still block get this long to go by themselves...
KILL = 10           # ...then they're asked to close, and at this point they're closed
GIVE_UP = 25        # what's still in the way then isn't the user's to close

Block = namedtuple("Block", "what who why mode uid pid")


def _bus(scope, service, path, iface, member, *args):
    """A D-Bus call's answer (its first value), None when it fails."""
    r = util.run("busctl", scope, "--json=short", "call", service, path, iface, member, *args, quiet=True, timeout=30)
    if r.returncode:
        return None
    try:
        return json.loads(r.stdout)["data"][0]
    except (ValueError, KeyError, IndexError):
        return True         # (it went through, and has nothing to say)


def _prop(scope, service, path, iface, name):
    r = util.run("busctl", scope, "--json=short", "get-property", service, path, iface, name, quiet=True, timeout=30)
    try:
        return json.loads(r.stdout)["data"] if r.returncode == 0 else None
    except (ValueError, KeyError):
        return None


def blocks(what):
    """Who blocks `what` ("shutdown", "sleep") now; those that only delay it don't count."""
    rows = _bus(*LOGIND, "ListInhibitors")
    return [b for b in (Block(*r) for r in (rows if isinstance(rows, list) else [])) if b.mode == "block" and what in b.what.split(":")]


def says(b):
    """A block in words: "T3 Code (Agents are working)"."""
    who = b.who if len(b.who) < 48 else b.who[:47].rstrip() + "…"
    return f"{who} ({b.why})" if b.why else who


def note(action):
    c = configparser.ConfigParser()
    c["General"] = {"action": action}
    with open(NOTE, "w") as f:
        c.write(f, space_around_delimiters=False)


def noted():
    """What the session was ended for ("shutdown", "reboot"), None when nobody said."""
    c = configparser.ConfigParser()
    try:
        c.read(NOTE)
        return c.get("General", "action") if c.get("General", "action") in END else None
    except configparser.Error:
        return None


def arm():
    """A new session: what the last one ended for doesn't count any more."""
    NOTE.unlink(missing_ok=True)


# ---------------------------------------------------------------- asked by the user
def _offer(title, body, button):
    """A notification with one button; True once it's pressed."""
    r = util.run("notify-send", "-a", "Atom Desktop", "-i", "system-shutdown", "-u", "critical", "-A", f"yes={button}",
                 "-h", "string:x-canonical-private-synchronous:atom-power", title, body, timeout=15 * 60, quiet=True)
    return r.stdout.strip() == "yes"


def go(action):
    """Do it, or say what's in the way (and offer to do it all the same: systemd asks for the password then)."""
    if action in END or action == "sleep":
        mine = os.getuid()
        held = [b for b in blocks("sleep" if action == "sleep" else "shutdown") if action == "sleep" or b.uid != mine]
        if held:
            util.log("power: %s waits for %s", action, "; ".join(map(says, held)))
            title = "The PC is kept awake" if action == "sleep" else "Something has to finish first"
            if _offer(title, "\n".join(map(says, held)), f"{WORDS[action]} anyway"):
                verb = {"sleep": "suspend", "reboot": "reboot", "shutdown": "poweroff"}[action]
                util.run("systemctl", verb, "--check-inhibitors=no", timeout=300)
            return True
    if action == "sleep":
        return util.run("systemctl", "suspend").returncode == 0
    note(action)
    return _bus("--user", KDE, "/Shutdown", KDE, ASK[action]) is not None


# ---------------------------------------------------------------- the session ended
def _ending():
    """Is the session over, or on its way out (and not just this unit started again)?"""
    path = _bus(*SYSTEMD, "GetUnit", "s", "graphical-session.target")
    if not isinstance(path, str):
        return True         # (not loaded: nothing graphical runs)
    unit = ("--user", "org.freedesktop.systemd1", path, "org.freedesktop.systemd1.Unit")
    return _prop(*unit, "ActiveState") != "active" or bool((_prop(*unit, "Job") or [0])[0])


def _helper():
    return _bus(*BUS, "NameHasOwner", "s", KDE) is True


def _going_down():
    return _prop(*LOGIND, "PreparingForShutdown") is True


def _release():
    """KDE's helper goes, and the session it holds ends: the login screen comes up."""
    pid = _bus(*BUS, "GetConnectionUnixProcessID", "s", KDE)
    if isinstance(pid, int) and pid > 1:
        _signal(pid, signal.SIGTERM)


def _signal(pid, sig):
    try:
        os.kill(pid, sig)
    except (ProcessLookupError, PermissionError):
        pass


def finish(clock=time.monotonic, sleep=time.sleep):
    """After the session: how it ended, in a word (for the log and the tests)."""
    if not _ending():
        return "still here"
    start = clock()
    while clock() - start < SETTLE:
        if _going_down():
            return "going down"
        if not _helper():
            return "logged out"
        sleep(0.25)
    action = noted()
    util.warn("power: the session ended for %s, and the PC is still on. In the way: %s", action or "something nobody noted",
              "; ".join(map(says, blocks("shutdown"))) or "nothing now")
    asked = set()
    while action and clock() - start < GIVE_UP:
        if _going_down():
            return "going down"
        can, do = END[action]
        if _bus(*LOGIND, can) == "yes" and _bus(*LOGIND, do, "b", "false") is not None:
            util.log("power: %s, asked again and granted", action)
            return "done"
        late = clock() - start
        for b in blocks("shutdown"):
            if b.uid == os.getuid() and b.pid != os.getpid() and late >= CLOSE:
                sig = signal.SIGKILL if late >= KILL else signal.SIGTERM
                if (b.pid, sig) not in asked:
                    asked.add((b.pid, sig))
                    util.log("power: closing %s, which still blocks the %s", says(b), action)
                    _signal(b.pid, sig)
        sleep(0.5)
    util.warn("power: couldn't %s the PC: back to the login screen", action or "tell whether to turn off or restart")
    _release()
    return "login screen"


def later():
    """finish(), outside the session that's ending (its own unit, which nothing in the session takes along)."""
    return subprocess.run(["systemd-run", "--user", "--collect", "--quiet", "--unit=atom-plasma-power-finish", "/usr/bin/python3",
                           str(util.ROOT / "bin/power.py"), "finish"], check=False).returncode == 0
