"""The first steps after an install: the card that says Atom is on the desktop, what a new login still brings, and a few
things to try (qml/Atom/Welcome.qml shows it, panels/welcome/Panel.qml draws it).

Only an install's first run starts it (atom/first.py), so an update never brings it up. It opens by itself twice: when the
install is through, and once after the next login, when everything it talks about is there. Between those it waits as a
small "First steps" above the taskbar, and it's over with Done, or at the login after that.
`~/.local/state/rice/welcome.json` has where it is: {session, logins, opened, tried, done}."""
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

from . import util

NAME = "welcome.json"
TRIES = ("launcher", "edge", "look", "pad", "control")          # (qml/Atom/Welcome.qml has their words)
TOPIC = "welcome"
USAGE = "usage: atom welcome [--json] | open | tried NAME | done     names: " + ", ".join(TRIES)


def path():
    """Its file; None in a test's own desktop, which mustn't touch this one's (it gives its own: ATOM_WELCOME_FILE)."""
    if own := os.environ.get("ATOM_WELCOME_FILE"):
        return Path(own)
    return None if os.environ.get("ATOM_NESTED") else util.STATE / NAME


def session():
    """This login, by a name the next one won't have (logind counts from 1 again after a restart)."""
    try:
        boot = Path("/proc/sys/kernel/random/boot_id").read_text().strip()
    except OSError:
        boot = ""
    try:
        r = subprocess.run(["loginctl", "show-user", str(os.getuid()), "-p", "Display", "--value"], capture_output=True,
                           text=True, timeout=5)
        login = r.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        login = ""
    return f"{boot}/{login or os.environ.get('XDG_SESSION_ID', '')}"


def _read():
    return util.load_own(path(), {}) if path() else {}


def _save(st):
    if path():
        util.save_json(path(), st)


def begin():
    """The install is through: the card's first time. Once: a first run that's asked for again brings no second one."""
    if path() and not path().exists():
        _save({"session": session(), "logins": 0, "opened": False, "tried": [], "done": False})


def start():
    """The shell is up: "card" (it opens), "small" (it waits above the taskbar) or "" (nothing to show). A plasmashell that
    only restarted finds it small."""
    st = _read()
    if not st or st.get("done"):
        return ""
    now = session()
    if st.get("session") != now:
        st.update(session=now, logins=int(st.get("logins") or 0) + 1, opened=False)
        if st["logins"] > 1:
            st["done"] = True
    show = "" if st.get("done") else "small" if st.get("opened") else "card"
    if show == "card":
        st["opened"] = True
    _save(st)
    return show


def tried(name):
    if name not in TRIES:
        raise util.Refused(f"'{name}' isn't one of the first steps ({', '.join(TRIES)})")
    st = _read()
    if st and name not in st.get("tried", []):
        st["tried"] = st.get("tried", []) + [name]
        _save(st)


def done():
    if st := _read():
        st["done"] = True
        _save(st)


def controller(devices=None):
    """A game controller is connected (the kernel gives each one a js number)."""
    if devices is None:
        try:
            devices = Path("/proc/bus/input/devices").read_text()
        except OSError:
            return False
    return bool(re.search(r"^H: Handlers=.*\bjs\d", devices, re.M))


def look(show=""):
    from . import first
    return {"show": show, "tried": _read().get("tried", []), "left": [what for what, _ in first.waiting()], "pad": controller()}


def cli(args):
    as_json, args = "--json" in args, [a for a in args if a != "--json"]
    if not args or args == ["start"]:           # start: the shell's, as it comes up
        got = look(start() if args else "")
        if as_json:
            print(json.dumps(got))
            return 0
        if got["left"]:
            print("Log out and in once for: " + "; ".join(got["left"]))
        print("Tried: " + (", ".join(got["tried"]) or "nothing yet") + ". `atom welcome open` shows the first steps.")
        return 0
    if args == ["open"]:
        import dbus
        try:
            bus = dbus.Interface(dbus.SessionBus().get_object("org.kde.plasmashell", "/Atom", introspect=False), "org.viviatech.Atom")
            bus.Post(TOPIC, json.dumps({"op": "open", "at": time.time()}), timeout=10)
        except dbus.DBusException:
            print("Atom's desktop isn't running here.", file=sys.stderr)
            return 1
    elif len(args) == 2 and args[0] == "tried":
        tried(args[1])
    elif args == ["done"]:
        done()
    else:
        sys.exit(USAGE)
    return 0
