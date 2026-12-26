"""Atom's compiled parts when the system changes under them.

A system update can bring another KWin or Qt than the ones Atom's builds here were made for: KWin takes an effect only
when it was built for its exact version (so the live glass, pkg/atom-glass, stops with every KWin update), and Qt a QML
plugin only from its own minor version or an older one. tend() builds those again. displayd runs it at the start of a
session, and when KWin's program changes on disk (--wait: the update may still be going), so the next login already has
them. What was built for another version when you logged in is taken in without another login.

A glass that crashes KWin is kept off by the effect itself (pkg/atom-glass/src/guard.h): tend() says so once, with a way
to try again (glass_on()).

    rice.py builds           what each part was built for, and whether it fits
    rice.py builds tend [--wait]
    rice.py builds glass on  use the live glass again after it was kept off
"""
import fcntl
import shutil
import time
from pathlib import Path

from . import install, kde, util
from .util import ROOT, STATE, log, warn

GUARD = STATE / "glass-guard.json"          # the effect's notes on its own starts (guard.h)
NOTES = STATE / "builds.json"               # {failed: {pkg: the system it didn't build on}, told: the guard's `off`}
LOCK = STATE / "builds.lock"
BUSY = ("/var/lib/pacman/db.lck",)          # there while a package manager works
FX = ("org.kde.KWin", "/Effects")
WHAT = {"atom-glass": "The live glass", "atom-native": "Atom's shell library", "atom-settings": "Atom Settings"}


def system():
    """The KWin and Qt here now: "KWin 6.8.5, Qt 6.13.0"."""
    return f"KWin {install.kwin_version() or '?'}, Qt {install.qt_version() or '?'}"


def outgrown():
    """{pkg: what it was built for} of the parts that are here and were made for another KWin or Qt."""
    out = {}
    kv = install.kwin_version()
    if install.GLASS.exists() and kv and install.glass_built_for() != kv:
        out["atom-glass"] = f"KWin {install.glass_built_for() or '?'}"
    for pkg, built in (("atom-native", install.NATIVE / "libatomnative.so"), ("atom-glass", install.GLASS),
                       ("atom-settings", install.SETTINGS_BIN)):
        if pkg not in out and built.exists() and install._other_qt(built):
            out[pkg] = f"Qt {install.built_for_qt(built)}"
    if "atom-native" not in out and install.KDE_WIDGETS.exists() and install.unlinked(install.KDE_WIDGETS):
        out["atom-native"] = "another Plasma"
    return out


def updating():
    """Is Atom's own updater at work? (It builds what it needs itself.)"""
    from . import updater
    r = util.run("systemctl", "--user", "is-active", updater.UNIT + ".service", quiet=True)
    return r.stdout.strip() in ("active", "activating")


def settle(quiet=30, most=1800):
    """Wait out a system update: until no package manager works and KWin's own files have rested `quiet` seconds."""
    files = [Path(f) for f in (shutil.which("kwin_wayland"), "/usr/lib/libkwin.so.6") if f]
    end = time.time() + most
    while time.time() < end:
        at = max((f.stat().st_ctime for f in files if f.exists()), default=0)
        if time.time() - at >= quiet and not any(Path(b).exists() for b in BUSY):
            return True
        time.sleep(5)
    return False


def running_kwin():
    """The version of the KWin that runs this session, or None."""
    r = util.run("qdbus6", "org.kde.KWin", "/KWin", "org.kde.KWin.supportInformation", quiet=True)
    for line in r.stdout.splitlines():
        if line.startswith("KWin version:"):
            return line.split(":", 1)[1].strip()
    return None


def _effects(call):
    r = util.run("qdbus6", *FX, f"org.kde.kwin.Effects.{call}", "atom_glass", quiet=True)
    return r.stdout.strip() if r.returncode == 0 else None


def glass_wanted():
    """Not switched off in KDE's Desktop Effects?"""
    conf = kde.kde_read(util.HOME / ".config/kwinrc").get(("Plugins",), {})
    return conf.get("atom_glassEnabled", "true").lower() != "false"


def glass_off():
    """When the effect kept itself off (seconds), for the build that's installed; 0: it isn't."""
    d = util.load_json(GUARD, {})
    try:
        return int(d["off"]) if int(d["build"]) == int(install.GLASS.stat().st_mtime) else 0
    except (OSError, KeyError, TypeError, ValueError):
        return 0


def take_in():
    """The running KWin loads the glass if it isn't running it and the one installed is made for it. True: it does now."""
    if _effects("isEffectLoaded") != "false" or not glass_wanted() or glass_off() or install.glass_built_for() != running_kwin():
        return False
    _effects("loadEffect")
    on = _effects("isEffectLoaded") == "true"
    (log if on else warn)("the live glass %s", "was built again for this KWin and runs" if on else "didn't load: KWin's log says why")
    return on


def glass_on():
    """Forget that the glass kept itself off, and use it now if KWin can."""
    GUARD.unlink(missing_ok=True)
    return take_in() or _effects("isEffectLoaded") == "true"


def _say(title, body, actions=None):
    from . import updater
    return updater.notify(title, body, actions=actions, icon="dialog-warning")


def tend(wait=False):
    """Builds what the system outgrew, and says what stays off. Returns the lines of what it did."""
    STATE.mkdir(parents=True, exist_ok=True)
    out = []
    with open(LOCK, "w") as held:
        try:
            fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return ["busy: another one is at it"]
        if wait and not settle():
            return ["the system update doesn't end: nothing built"]
        if updating():
            return ["an update of Atom is going on: it builds what's needed"]
        notes = util.load_json(NOTES, {})
        here, failed = system(), notes.get("failed") or {}
        new = []
        for pkg, was in outgrown().items():
            if failed.get(pkg) == here:             # (tried on this very system: said once, not at every login)
                continue
            r = util.run("nice", "-n", "15", str(ROOT / "pkg" / pkg / "build.sh"), timeout=1200)
            if r.returncode == 0:
                failed.pop(pkg, None)
                out.append(f"{pkg}: built again for {here} (was {was})")
                log("%s", out[-1])
            else:
                failed[pkg] = here
                new.append(pkg)
                out.append(f"{pkg}: didn't build for {here}")
        if new:
            _say("Atom didn't fit the system update", "\n".join(
                f"{WHAT[p]} didn't build for {here}." for p in new)
                + ("\nThe glass shows the wallpaper until it does." if "atom-glass" in new else "")
                + "\natom builds tells more.")
        if take_in():
            out.append("the live glass runs")
        off = glass_off()
        tell = off and off != notes.get("told")
        util.save_json(NOTES, {"failed": failed, "told": off or notes.get("told", 0)})
    if tell:
        out.append("the live glass keeps itself off")
        warn("the live glass is off: KWin went down three times in a row with it")
        if _say("Live glass is off", "KWin crashed three times in a row with it on, so Atom's glass shows the wallpaper for now. "
                "It comes back with the next update of it.", actions={"again": "Try it now"}) == "again":
            glass_on()
    return out


def main(args):
    if not args:
        print("\n".join(status()))
    elif args[0] == "tend" and set(args[1:]) <= {"--wait"}:
        print("\n".join(tend("--wait" in args)) or "every part fits")
    elif args == ["glass", "on"]:
        print("the live glass runs" if glass_on() else "the live glass loads at the next login")
    else:
        raise util.Refused("atom builds [tend [--wait] | glass on]")


def status():
    """The lines of `rice.py builds`."""
    notes = util.load_json(NOTES, {})
    old, here = outgrown(), system()
    lines = [f"here: {here}"]
    for pkg, built in (("atom-native", install.NATIVE / "libatomnative.so"), ("atom-glass", install.GLASS),
                       ("atom-settings", install.SETTINGS_BIN)):
        what = ("not built" if not built.exists() else f"made for {old[pkg]}: needs a rebuild" if pkg in old else "fits")
        lines.append(f"{pkg}: {what}" + (f" (it didn't build here: run {ROOT / 'pkg' / pkg / 'build.sh'} to see why)"
                                         if (notes.get("failed") or {}).get(pkg) == here else ""))
    if glass_off():
        lines.append("the live glass keeps itself off: KWin went down three times in a row with it "
                     f"(since {time.strftime('%Y-%m-%d %H:%M', time.localtime(glass_off()))}). atom builds glass on: try again")
    return lines
