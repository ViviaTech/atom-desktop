"""What this machine has, for whatever only works with it.

`KNOWN` is what Atom looks for itself: a word -> (what it's called, how it's found). `found()` looks once per process. What an
add-on needs besides, it says how to find itself (addons/format.py Need); `has()` answers for both.
Which modules are on is atom/modules.py's: `feature()` and `report()` ask it.

    has(need)          is it here? a Need, one of the words, or several of those of which any one will do
    named(need)        what it's called, for a sentence: "Steam", "an ASUS keyboard or a Razer keyboard"
    report()           what was found and what's on (`atom doctor` shows it)
"""
import functools
import os
from pathlib import Path

from . import util
from .util import HOME


def _bus_has(name, system=False):
    r = util.run("qdbus6", *(["--system"] if system else []), name, quiet=True, timeout=5)
    return r is not None and r.returncode == 0


def _a_type_of_power(kind):
    import glob
    return any(Path(p, "type").read_text().strip() == kind for p in glob.glob("/sys/class/power_supply/*") if Path(p, "type").exists())


def _which(name):
    import shutil
    return shutil.which(name)


def _command(*names):
    return lambda: any(_which(n) for n in names)


def _steam(*under):
    return lambda: any(any((HOME / d).glob(u)) for u in under for d in (".local/share/Steam", ".steam/steam"))


def _razer():
    import glob
    return any(Path(p).read_text().strip().lower() == "1532" for p in glob.glob("/sys/bus/usb/devices/*/idVendor"))


def _uinput():
    import importlib.util
    return os.access("/dev/uinput", os.W_OK) and importlib.util.find_spec("evdev") is not None


KNOWN = {
    "battery": ("a battery", lambda: _a_type_of_power("Battery")),
    "asus_keyboard": ("an ASUS keyboard", lambda: _bus_has("xyz.ljones.Asusd", system=True)),
    "razer": ("a Razer keyboard", _razer),
    "krohnkite": ("Krohnkite", lambda: any(d.is_dir() for d in (HOME / ".local/share/kwin/scripts/krohnkite", Path("/usr/share/kwin/scripts/krohnkite")))),
    "nvidia": ("an NVIDIA graphics card", _command("nvidia-smi")),
    "arch": ("Arch Linux", lambda: bool(_which("pacman")) and bool(_which("checkupdates"))),
    "aur_helper": ("paru or yay", _command("paru", "yay")),
    "limine": ("Limine", _command("limine")),               # (/boot itself may be root-only)
    "plymouth": ("Plymouth", _command("plymouth-set-default-theme")),
    "plasma_login": ("Plasma Login Manager", lambda: any(Path(p).exists() for p in ("/etc/plasmalogin.conf", "/usr/lib/systemd/system/plasmalogin.service"))),
    "vscode": ("VS Code", _command("code")),
    "zen": ("Zen", lambda: (HOME / ".local/share/zen").is_dir() or _command("zen-browser")()),
    "uinput": ("controller support (uinput)", _uinput),
    "steam": ("Steam", _steam("steamapps")),
    "steam_user": ("a Steam login", _steam("userdata/*/config/localconfig.vdf")),               # (someone logged in once)
    "room_drivers": ("a driver for your lights (room.json)", lambda: (HOME / ".config/atom-plasma/room.json").is_file()),
}


@functools.cache
def found():
    """{word: is it here}, looked for once per process."""
    return {word: bool(look()) for word, (_, look) in KNOWN.items()}


@functools.cache
def _looked(commands, paths):
    return any(_which(c) for c in commands) or any((HOME / p.removeprefix("~/")).exists() for p in paths)


def has(need):
    if isinstance(need, str):
        return found().get(need, False)
    if isinstance(need, tuple) and not hasattr(need, "id"):
        return any(has(n) for n in need)
    return _looked(need.commands, need.paths) if need.commands or need.paths else found().get(need.id, False)


def named(need):
    if isinstance(need, str):
        return KNOWN[need][0] if need in KNOWN else need.replace("_", " ")
    if isinstance(need, tuple) and not hasattr(need, "id"):
        return " or ".join(named(n) for n in need)
    return need.name or named(need.id)


def feature(name, cfg=None):
    """Is the module `name` on?"""
    from . import modules
    return modules.is_enabled(name, cfg)


def report(cfg=None):
    from . import modules
    cfg = util.settings() if cfg is None else cfg
    f = found()
    lines = ["found:    " + ", ".join(k for k, v in f.items() if v),
             "missing:  " + (", ".join(k for k, v in f.items() if not v) or "nothing")]
    for a in modules.discover():
        setting, tag = modules.mode(a, cfg), f"[{a.tier}]"
        lines.append(f"{'on ' if modules.is_enabled(a, cfg) else 'off'}  {a.id:<16} {tag:<10} {a.line}" + (f"  [set {setting}]" if setting != "auto" else ""))
    return "\n".join(lines)
