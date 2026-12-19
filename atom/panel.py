"""Plasma's panels from Atom's side: plasmashell's scripting (shell()), the widgets every bar is made of (their
plugin ids; the modules' meter widgets), a screen's bar thickness, and the docked bar's floor (palette `_floor`).

Atom's own bars (com.viviatech.bar: qml/AtomBar, atom/bar.py) draw their islands themselves. Before 2.0 Atom styled
KDE's panel with Panel Colorizer (islands = widget groups between spacers); atom/bar.py ensure() converts such a bar
whenever its screen is present (a backup first), so nothing here drives Colorizer any more.

Every screen's bar (the same islands everywhere: they show on ONE screen at a time, the pointer's unless a fullscreen
window covers it; kwin/rice_islands fades the bars in and out):
  [launcher]  [pins] ........ [Claude | system rings] [status | tiling | power] [clock]
"""
import math
import subprocess

from . import palette, util
from .util import HOME

TASKS = "com.viviatech.glimpse"               # Glimpse: pinned apps on the bar, open windows in its top strip
TILING = "com.viviatech.tiling"
LAUNCHER = "com.viviatech.launcher"           # replaces Kickoff (favourites are Plasma's shared ones)
CLOCK = "com.viviatech.clock"                 # the clock island (its calendar on the sheet); replaces the stock clock
STATUS = "com.viviatech.status"               # the status island (tray icons, system state, the control center);
                                           # replaces Plasma's system tray
mix = palette.mix_srgb     # the bar has always blended in sRGB
DOCK_MS = 260              # free <-> docked (qml/AtomBar Bar.qml dockP, Atom FloorWindow)
BAR_PX = 49                # a bar's thickness at UI size 1 (logical px): 56 on the desk monitors at today's size
FLOOR_ALPHA = 0.86         # the docked bar's floor


def floor(p):
    """The docked bar's floor (the palette's `_floor`): the bar's styles fill a docked bar with it, and the shell
    keeps the same glass on a docked screen whose islands went to another screen (Atom FloorWindow)."""
    return {"color": mix(mix(p["background"], "#ffffff", 0.03), p["primary"], 0.03), "alpha": FLOOR_ALPHA,
            "edge": mix(p["primary"], p.get("tertiary", p["primary"]), 0.5), "edgeAlpha": 0.34, "sheen": 0.06}


def shell(js):
    """Runs a plasmashell script; returns what it print()s. Over D-Bus from here, not through qdbus6: a
    script is one argument, and a command line's argument can't pass 128 KB (a bar's layout script can grow)."""
    import dbus
    try:
        ps = dbus.Interface(dbus.SessionBus().get_object("org.kde.plasmashell", "/PlasmaShell", introspect=False),
                            "org.kde.PlasmaShell")
        return str(ps.evaluateScript(js, timeout=60)).strip()
    except dbus.DBusException as e:
        raise subprocess.CalledProcessError(1, "org.kde.PlasmaShell.evaluateScript", stderr=str(e)) from e


def bar_plasmoids(slot="meters", cfg=None, include_disabled=True):
    """Module plasmoids targeting `slot`, in display order.
    When include_disabled=True, includes all discovered modules whose plasmoid is installed so toggling
    them hides/shows them live without rebuilding the panel."""
    from . import modules
    mods = [m for m in modules.discover() if m["bar_slot"] == slot and m["plasmoid"]]
    if include_disabled:
        return [m["plasmoid"] for m in mods if m["plasmoid_path"] or (HOME / ".local/share/plasma/plasmoids" / m["plasmoid"]).exists()]
    return [m["plasmoid"] for m in mods if modules.is_enabled(m["id"], cfg)]


def meter_plasmoids(cfg=None, include_disabled=True):
    """Meters-island module plasmoids in display order (ahead of com.viviatech.sysstats)."""
    return bar_plasmoids("meters", cfg=cfg, include_disabled=include_disabled)


def missing_meter_plasmoids(cfg=None):
    """Enabled meters-slot module plasmoids that aren't on every running Atom bar yet."""
    want = set(meter_plasmoids(cfg, include_disabled=False))
    if not want:
        return []
    from . import bar
    try:
        bars = [b for b in bar.bars() if b["kind"] == "atom"]
    except Exception:
        return []
    missing = set()
    for b in bars:
        missing |= want - {w["type"] for w in b.get("widgets", [])}
    return sorted(missing)


def sync_meter_modules(cfg=None):
    """Puts enabled meter modules' widgets on every Atom bar that lacks one (in its meters island: the island holding
    the system rings, else a new one at the end's start). Returns the plasmoids still missing after."""
    from . import bar
    missing = missing_meter_plasmoids(cfg)
    if missing:
        try:
            bar.add_meters(missing)
        except Exception as e:
            util.warn("bars: meter widgets not added: %s", e)
        missing = missing_meter_plasmoids(cfg)
    return missing


def free_clipboard_key():
    """Meta+V belonged to plasmashell's clipboard applet (Klipper's "show-on-mouse-pos"); the status island
    takes it over (its panel shows the clipboard's history), so the old binding lets go of it first."""
    action = ["plasmashell", "show-on-mouse-pos", "plasmashell", "Show Clipboard Items at Mouse Position"]
    subprocess.run(["busctl", "--user", "call", "org.kde.kglobalaccel", "/kglobalaccel", "org.kde.KGlobalAccel",
                    "setForeignShortcutKeys", "asa(ai)", "4", *action, "0"], capture_output=True)


def _qround(x):
    return math.floor(x + 0.5)


def bar_thickness(s):
    """A screen's bar thickness: BAR_PX at its UI size, nudged by a pixel or two where a fractional scale
    would misplace its edges. KWin rounds such a screen's logical height (1440 px at 1.15 = 1252.17 -> 1252)
    and puts a bottom bar's top and height each on the pixel grid, so some thicknesses end a row short of the
    edge (69 on that screen: 1360 + 79 = 1439). And a maximized window ends where the bar starts, but its
    edge rounds down where the bar's rounds up: a bar whose top falls past the middle of a pixel leaves a row
    of wallpaper between them (54 there: 1198 x 1.15 = 1377.7). Among the thicknesses that reach the edge,
    the nearest whose top lands on a whole pixel, else in the first half of one, else the nearest."""
    want = round(BAR_PX * s["ui"])
    d = s.get("display") or {}
    scale, h = d.get("scale") or 1, d.get("h")
    if not h or float(scale).is_integer():
        return want
    px, H = _qround(h * scale), round(h)
    reaches = lambda t: _qround((H - t) * scale) + _qround(t * scale) >= px
    top = lambda t: round(((H - t) * scale) % 1, 6) % 1      # where the bar's top falls inside a pixel
    near = [t for t in (want, want - 1, want + 1, want - 2, want + 2) if reaches(t)]
    return next((t for t in near if top(t) == 0), None) or next((t for t in near if top(t) < 0.5), None) \
        or (near[0] if near else want)


def ensure_bars(ss, cfg):
    """One Atom bar on every screen, each as thick as its screen's UI size asks (atom/bar.py ensure()). Returns the
    new bars' ids."""
    from . import bar
    return bar.ensure(ss, cfg)
