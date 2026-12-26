"""What it takes to show a change of a setting that nothing reads live: each option names one (`applies`)."""
import subprocess
import sys
from pathlib import Path

from .. import util


def _by_itself(*args):
    """A command of its own, that nothing waits for."""
    subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


KDES = {"fonts", "pointer", "apps", "effects", "frame", "kwin"}


def told(want, changes):
    """The programs that show it read KDE's settings again (`want`: those of KDES that `changes` ask for)."""
    from .. import apps, kde, kwin, materials
    from . import kdekeys
    try:
        if "fonts" in want:
            kdekeys.mirror()                    # (the shell's own: Tokens.qml)
            kde.changed(kde.FONTS)
            apps.dress_terminals()
        if "pointer" in want:
            kde.changed(kde.POINTER)
        if "apps" in want:
            kde.changed(kde.STYLE_OF_APPS)
        if "effects" in want:
            kwin.switch_effects({c.option.path: c.after for c in changes if c.option.applies == "effects"})
        if "frame" in want:
            kwin.reframe()
            if any(c.option.path == "windows.corners" for c in changes):
                materials.windows_again()       # (the windows' material has their corners)
        if want & {"frame", "kwin"}:
            kwin.reconfigure()
    except Exception as e:                      # (it's written: whoever starts next has it)
        util.warn("telling KDE of %s: %s: %s", ", ".join(sorted(want)), type(e).__name__, e)


def run(changes, themed=False):
    """Does what `changes` (already written) ask for, once each. `themed`: everything the theme is made of is done again too (a
    wallpaper changed). Returns what couldn't be done, in words."""
    want = {c.option.applies for c in changes} - {""} | ({"theme"} if themed else set())
    if not want:
        return []
    for name, when in (("weather.py", {"weather"}), ("agenda.py", {"weather", "calendar"})):       # (a city can have a holiday of its own)
        if want & when:
            _by_itself(sys.executable, str(util.ROOT / "bin" / name), "--force")
    if "gamekeeper" in want:            # (it acts on its options when its watcher runs)
        _by_itself("systemctl", "--user", "start", "--no-block", "atom-plasma-gamekeeper.service")
    if not (want := want - {"weather", "calendar", "gamekeeper"}):
        return []
    # what KDE keeps: its files say it already (kdekeys.py), now what runs hears of it
    if ours := want & KDES:
        told(ours, changes)
        if not (want := want - ours):
            return []
    from .. import apps, bar, icons, lock, materials, modules, reconcile, screens, theme, walls
    from ..desk import show
    util.hold_lock()        # (the palettes change)
    cfg, failed = util.settings(), []
    of = lambda name: [c for c in changes if c.option.applies == name]

    for mid in dict.fromkeys(c.option.path.removeprefix("modules.").removesuffix(".mode") for c in of("module")):
        try:
            modules.follow(mid)
        except modules.Incomplete as e:
            failed += [f"{modules.get(mid).name}: {x}" for x in e.failed]
    if "size" in want:
        if sized := {c.screen or "*" for c in of("size") if c.option.path == "ui.size"}:        # (a bar resized by hand follows again)
            bar.take_size(sorted(sized))
    if "theme" in want:                 # (it brings all that's in the palettes, and the icons and the lights)
        ss = screens.screens(cfg)
        if "size" in want:
            theme.refit(ss)
        failed += theme.retheme(ss, Path(walls.pick("restore")), cfg)
        want -= {"size", "desk", "strip", "icons", "lights", "materials"}
    if "size" in want:
        reconcile.run()                 # (each screen's palette, its bars)
        want -= {"desk", "strip"}
    if "desk" in want and not show.again(cfg):      # (from what's on file: the screens and their pictures are the same)
        show.publish(screens.screens(cfg), cfg)
    if "follow" in want:
        apps.follow({c.option.path.rpartition(".")[2] for c in of("follow") if c.after is not False})
    if "materials" in want:
        materials.apply(cfg=cfg)
    if "strip" in want:
        screens.retop(cfg)
    if "icons" in want:
        now = icons.current(cfg)
        icons.apply(theme.accent(cfg) if now == icons.ATOMS else "", now)
    if "lights" in want:
        theme.apply_rgb()
    if "hours" in want:                 # (the shell's own clocks follow by themselves)
        lock.refresh(cfg)
    if "lock" in want and lock.sync(cfg) is False and lock.on(cfg):
        failed.append("the lock screen (Plasma's didn't open Atom's on a try, so its own stays)")
    elif "lock" in want and (why := lock.refused(cfg)):
        failed.append(f"the lock screen ({why})")
    return failed
