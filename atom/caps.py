"""What this machine has, and backwards-compatible feature queries backed by `atom.modules`.

`found()` probes hardware and installed software once per process: what Core asks about, and what the modules'
manifests do (`probes`: a command, or a path in the home).
Feature/module enablement (`auto | on | off`) is unified in `atom/modules.py`; `caps.feature()`
and `caps.report()` delegate to it so existing callers and `settings.json` `features.*` stay
100% compatible.

    caps.report()      what was found and what's on (rice.py doctor shows it)
"""
import functools
import glob
import importlib.util
import os
import shutil
from pathlib import Path

from . import util
from .util import HOME


def _bus_has(name, system=False):
    r = util.run("qdbus6", *(["--system"] if system else []), name, quiet=True, timeout=5)
    return r is not None and r.returncode == 0


@functools.cache
def found():
    """{capability: bool}, probed once per process."""
    from . import modules
    own = {name: any(any(shutil.which(c) for c in p["commands"])
                     or any((HOME / path.removeprefix("~/")).exists() for path in p["paths"]) for p in probes)
           for name, probes in modules.probes().items()}
    return own | {
        "battery": any(Path(p, "type").read_text().strip() == "Battery"
                       for p in glob.glob("/sys/class/power_supply/*") if Path(p, "type").exists()),
        "asus_keyboard": _bus_has("xyz.ljones.Asusd", system=True),
        "razer": any(Path(p).read_text().strip().lower() == "1532" for p in glob.glob("/sys/bus/usb/devices/*/idVendor")),
        "krohnkite": (HOME / ".local/share/kwin/scripts/krohnkite").is_dir()
                     or Path("/usr/share/kwin/scripts/krohnkite").is_dir(),
        "nvidia": bool(shutil.which("nvidia-smi")),
        "arch": bool(shutil.which("pacman")) and bool(shutil.which("checkupdates")),
        "aur_helper": bool(shutil.which("paru") or shutil.which("yay")),
        "limine": bool(shutil.which("limine")),        # (/boot itself may be root-only)
        "plymouth": bool(shutil.which("plymouth-set-default-theme")),
        "plasma_login": Path("/etc/plasmalogin.conf").exists() or Path("/usr/lib/systemd/system/plasmalogin.service").exists(),
        "vscode": bool(shutil.which("code")),
        "zen": (HOME / ".local/share/zen").is_dir() or bool(shutil.which("zen-browser")),
        "uinput": os.access("/dev/uinput", os.W_OK) and importlib.util.find_spec("evdev") is not None,
        "steam": any((HOME / d / "steamapps").is_dir() for d in (".local/share/Steam", ".steam/steam")),
        "steam_user": any(any((HOME / d).glob("userdata/*/config/localconfig.vdf"))      # (someone logged in once)
                          for d in (".local/share/Steam", ".steam/steam")),
        "room_drivers": (HOME / ".config/atom-plasma/room.json").is_file(),
    }


def feature(name, cfg=None):
    """Is this feature/module on? Delegates to the unified registry in `atom.modules`."""
    from . import modules
    cfg = util.settings() if cfg is None else cfg
    if modules.get(name) is not None:
        return modules.is_enabled(name, cfg)
    # a name that isn't a module's: on, unless the settings say off
    return str(modules._section(cfg, "features").get(name, "auto")).lower() not in ("off", "false", "0")


def report(cfg=None):
    from . import modules
    cfg = util.settings() if cfg is None else cfg
    f = found()
    lines = ["found:    " + ", ".join(k for k, v in f.items() if v),
             "missing:  " + (", ".join(k for k, v in f.items() if not v) or "nothing")]
    for m in modules.discover():
        setting = modules.mode(m["id"], cfg)
        on = modules.is_enabled(m["id"], cfg)
        tag = f"[{m['tier']}]"
        lines.append(f"{'on ' if on else 'off'}  {m['id']:<16} {tag:<10} {m['subtitle']}"
                     + (f"  [set {setting}]" if setting != "auto" else ""))
    return "\n".join(lines)
