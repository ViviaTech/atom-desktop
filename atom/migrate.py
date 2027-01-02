"""Upgrades of the rice's saved state, run once each (~/.local/state/rice/state-version), by a command that has the
lock (screens.screens()): one that only reads leaves the state as it is. A new install starts at today's version. (2 and
3 were from before the first release.)

4 (2026-12-06): migrate legacy personal com.<ns>.* / org.<ns>.* plasmoid, Look-and-Feel, and
  atom-pad-im identifiers in KDE/Plasma config files to com.viviatech.* / org.viviatech.*.
5 (2026-12-19, 2.0): Atom's bars no longer use Panel Colorizer: its presets (state/colorizer) and apply hashes
  (cache/colorizer) go. The bars themselves are converted by atom/bar.py ensure(), screen by screen as they show up.
6 (2026-12-26, 3.0): settings.json and the saved looks say everything by today's names (atom/options/format.py), as the
  shell reads them; settings.v2.json and presets.v2.json are what they were. `atom install` does it too, before the new shell starts.
7 (2026-12-26, 3.0): the desktop is a list of widgets (atom/desk): the clock's settings are the clock's (their format 4), and the
  places Atom kept for the old ones go (cache/layout, cache/lock).
8 (2027-01-02): taskbar.docked.* defaults to "auto" ("as the bar") so the docked plate follows the bar's own choices until
  overridden (settings format 6, saved looks format 5; empty/auto docked values become "as the bar", real choices stay).
"""
from pathlib import Path
import re
import shutil

from . import util
from .util import STATE

VERSION_FILE = STATE / "state-version"
VERSION = 8


def version():
    """The saved state's version, None on a new install."""
    try:
        return int(VERSION_FILE.read_text().strip())
    except (OSError, ValueError):
        return None


def upgrade():
    """Bring the saved state up to VERSION (no-op when it's there)."""
    v = version()
    if v is not None and v >= VERSION:
        return
    if v is not None and v < 4:
        namespace_v4()
    if v is not None and v < 5:
        colorizer_v5(VERSION_FILE.parent, util.HOME / ".cache/rice")
    try:
        names_v7()
    except util.Refused as e:           # (one that can't be read: Atom goes on with what it said last, and this is tried again)
        util.warn("%s", e)
        return
    for d in ("layout", "lock"):
        shutil.rmtree(util.CACHE / d, ignore_errors=True)
    util.write_if_changed(VERSION_FILE, f"{VERSION}\n")
    if v is not None:
        util.log("state upgraded to version %d", VERSION)


def names_v7():
    """settings.json and the saved looks in today's names. Returns whether they weren't."""
    from . import presets
    from .options import format as names
    was = [util.text(f) for f in (util.SETTINGS, presets.PRESETS)]
    with util.edit_settings():          # (it saves what it reads in another way than it's written)
        pass
    if presets.PRESETS.exists():
        if before := [p.get("format", 1) for p in util.load_json(presets.PRESETS, []) or [] if isinstance(p, dict) and p.get("format", 1) < names.LOOKS]:
            util.write_if_changed(presets.PRESETS.with_name(f"presets.v{min(before)}.json"), was[1])
        presets.save_presets(presets.presets())
    return was != [util.text(f) for f in (util.SETTINGS, presets.PRESETS)]


_ATOM_PLASMOIDS = "launcher|glimpse|desk|shell|clock|status|sysstats|session|tiling|claudeusage|geminiusage"
_PLASMOID_RE = re.compile(rf"\bcom\.(?!viviatech\.)[a-z0-9_]+\.({_ATOM_PLASMOIDS})\b")
_LNF_RE = re.compile(r"\bcom\.(?!viviatech\.)[a-z0-9_]+\.rice\b")
_PAD_IM_RE = re.compile(r"\borg\.(?!viviatech\.)[a-z0-9_]+\.atom-pad-im\.desktop\b")


def _rewrite_regex(path, pattern, repl):
    try:
        old = path.read_text()
    except (OSError, UnicodeDecodeError):
        return False
    new = pattern.sub(repl, old)
    if new == old:
        return False
    util.write_if_changed(path, new)
    return True


def namespace_v4(config_dir=None):
    """Rewrite legacy personal com.<ns>.* / org.<ns>.* IDs in KDE/Plasma config files to ViVia Technologies."""
    cfg = Path(config_dir) if config_dir is not None else (util.HOME / ".config")
    _rewrite_regex(cfg / "plasma-org.kde.plasma.desktop-appletsrc", _PLASMOID_RE, r"com.viviatech.\1")
    for name in ("kdeglobals", "ksplashrc"):
        _rewrite_regex(cfg / name, _LNF_RE, "com.viviatech.rice")
    _rewrite_regex(cfg / "kwinrc", _PAD_IM_RE, "org.viviatech.atom-pad-im.desktop")


def colorizer_v5(state=None, cache=None):
    """Panel Colorizer's leftovers from Atom before 2.0: the looks written as its presets and the apply hashes."""
    for d in ((state or STATE) / "colorizer", (cache or util.CACHE) / "colorizer"):
        shutil.rmtree(d, ignore_errors=True)
