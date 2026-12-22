"""What Atom changed outside its own folders, on record as it's changed, so that `rice.py uninstall` (atom/uninstall.py)
can put it back: ~/.local/state/rice/changes.json. Each change is written there before it's made.

  keys      KDE's config files: {file: {group: {key: [the value before Atom, the one Atom wrote last]}}}, raw (still
            escaped), null for a key that isn't there. The first value stays, however often Atom writes the key again.
            kde.kde_set() records its own; tracked() is for the programs that write KDE's files themselves
  files     what Atom writes whole: {file: a hash of the last text}. write() never touches one that isn't Atom's:
            those are `kept`
  texts     files of KDE's that Atom gives another text: {file: the text before, or null for no file}
  links     {link: where it pointed before Atom's took its place} (links into this repo tell for themselves)
  units     {unit: what `systemctl is-enabled` said before Atom masked it}
  panels    KDE's panels a bar of Atom's took the place of: {screen: {id, groups (Plasma's config of it), view}}
  packages  what the installer had the package manager install

A copy that was installed before there was a record starts with what is known to be Atom's (adopt()): its keys as if
they had been KDE's defaults. Paths in the home start with ~/; what's outside it isn't recorded."""
import contextlib
import hashlib
from pathlib import Path

from . import util


OURS = "plasma-rice/"         # the files Atom generates say in their first lines what wrote them (~/.config/plasma-rice/...)


def path():
    return util.STATE / "changes.json"


def short(p):
    p = str(p)
    home = str(util.HOME) + "/"
    return "~/" + p[len(home):] if p.startswith(home) else p


def full(p):
    return util.HOME / p[2:] if p.startswith("~/") else Path(p)


def in_home(p):
    return Path(p).is_relative_to(util.HOME)


def digest(text):
    return hashlib.sha1(text.encode()).hexdigest()


def _older_install():
    """Is Atom here from before it kept a record? (An uninstall leaves the saved state, and takes the drop-in.)"""
    return (util.HOME / ".config/systemd/user/plasma-plasmashell.service.d/rice.conf").exists()


def load():
    """The record as it is ({} sections when there's none)."""
    d = util.load_own(path(), {})
    for k in ("keys", "files", "texts", "links", "units", "panels", "pending"):
        d.setdefault(k, {})
    for k in ("kept", "packages"):
        d.setdefault(k, [])
    return d


def whole():
    """The record with everything in it: an older copy's adopted, what was pending finished. Saves nothing."""
    d = load()
    if not path().exists() and _older_install():
        adopt(d)
    _finish_pending(d)
    return d


@contextlib.contextmanager
def edit():
    """The record, to add to: read under its lock, saved at the end if it changed."""
    with util.locked("changes"):
        new, before = not path().exists(), load()
        d = whole()
        yield d
        if new or d != before:
            util.save_json(path(), d, indent=1, sync=True)


# ---------------------------------------------------------------- KDE's config files
def _group(g):
    return "][".join(g if isinstance(g, tuple) else (g,))


def groups_of(name):
    return tuple(name.split("]["))


def _note(d, file, changed):
    f = d["keys"].setdefault(short(file), {})
    for g, keys in changed.items():
        for k, (before, after) in keys.items():
            entry = f.setdefault(_group(g), {}).setdefault(k, [before, after])
            entry[1] = after


def keys(file, changed):
    """KDE config keys about to change: {group: {key: (raw value now, raw value then)}}, None for no such key."""
    if changed and in_home(file):
        with edit() as d:
            _note(d, file, changed)


def _finish_pending(d):
    """What a program changed in the files tracked() watched, once it's done (or was interrupted)."""
    from . import kde
    for file, was in list(d["pending"].items()):
        was = {groups_of(g): ks for g, ks in was.items()}
        now = kde.kde_read(full(file))
        diff = {}
        for g in {**was, **now}:
            a, b = was.get(g, {}), now.get(g, {})
            ks = {k: (a.get(k), b.get(k)) for k in {**a, **b} if a.get(k) != b.get(k)}
            if ks:
                diff[g] = ks
        if diff:
            _note(d, full(file), diff)
        del d["pending"][file]


@contextlib.contextmanager
def tracked(*names):
    """Around a program that writes KDE's config files itself (files in ~/.config): the keys it changed are recorded."""
    from . import kde
    files = [util.HOME / ".config" / n for n in names]
    with edit() as d:
        was = {short(f): {_group(g): ks for g, ks in kde.kde_read(f).items()} for f in files}
        d["pending"].update(was)
    try:
        yield
    finally:
        with edit() as d:   # (from this one's own copy: another process may have finished what was pending too early)
            d["pending"].update(was)
            _finish_pending(d)


# ---------------------------------------------------------------- files, links, units, packages
def write(file, text, ours=()):
    """util.write_if_changed() for a file outside Atom's folders. One that's there and isn't Atom's (not on record as it
    is, none of the words `ours` in it) stays as it is, on record as `kept`. True if it changed."""
    if not in_home(file):
        return util.write_if_changed(file, text)
    file, name = Path(file), short(file)
    try:
        cur = file.read_text()
    except FileNotFoundError:
        cur = None
    except (OSError, ValueError):
        cur = ""
    rec = load()
    if cur is not None and cur != text and rec["files"].get(name) != digest(cur) and not any(w in cur for w in ours):
        if name not in rec["kept"]:
            with edit() as d:
                d["kept"].append(name)
                d["files"].pop(name, None)
            util.log("%s is yours: left as it is", name)
        return False
    if cur == text and name in rec["files"]:
        return False
    with edit() as d:
        d["files"][name] = digest(text)
        if name in d["kept"]:
            d["kept"].remove(name)
    return util.write_if_changed(file, text)


def wrote(file, text):
    """A file of Atom's about to be written with `text` (one of the person's in its place is the caller's to spare)."""
    if in_home(file):
        with edit() as d:
            d["files"][short(file)] = digest(text)


def text(file):
    """A small file of KDE's about to get another text."""
    with edit() as d:
        d["texts"].setdefault(short(file), util.text(file) if Path(file).exists() else None)


def link(where, before):
    """A link of Atom's about to take the place of one that pointed to `before`."""
    if in_home(where):
        with edit() as d:
            d["links"].setdefault(short(where), before)


def unit(name, state):
    """A unit of the system's about to be masked, `state` until now."""
    with edit() as d:
        d["units"].setdefault(name, state)


def panel(screen, data):
    """KDE's panel a bar of Atom's takes the place of on Plasma screen `screen`."""
    with edit() as d:
        d["panels"].setdefault(str(screen), data)


def packages(names):
    if names:
        with edit() as d:
            d["packages"] += [n for n in names if n not in d["packages"]]


# ---------------------------------------------------------------- installs from before there was a record
def known_keys():
    """[(file in ~/.config or absolute, {group: {key: value}})] of every KDE setting Atom writes with a value of its own."""
    from . import apps, kwin, terminals
    return [*kwin.chrome_keys(), *apps.setup_keys(), *terminals.chrome_keys()]


def adopt(d):
    """Fills an empty record for a copy that's older than it: keys that hold what Atom writes count as KDE's defaults
    before it, files Atom generates (they say so in their first lines) as its own."""
    from . import kde
    for name, groups in known_keys():
        file = Path(name) if Path(name).is_absolute() else util.HOME / ".config" / name
        have, found = kde.kde_read(file), {}
        for g, ks in groups.items():
            g = g if isinstance(g, tuple) else (g,)
            for k, v in ks.items():
                now = have.get(g, {}).get(k)
                if now is not None and now == kde.raw(v):
                    found.setdefault(g, {})[k] = (None, now)
        if found:
            _note(d, file, found)
    for name, mine in ADOPT.items():
        file = util.HOME / ".config" / name
        found = {}
        for g, ks in kde.kde_read(file).items():
            hit = {k: (None, v) for k, v in ks.items() if mine(g, k, v)}
            if hit:
                found[g] = hit
        if found:
            _note(d, file, found)
    d["units"].setdefault("plasma-krunner.service", "static")
    d["adopted"] = True


def _scheme_keys(g, k, _v):
    return g[0].startswith(("Colors:", "ColorEffects:")) or g == ("WM",)


def _is_rice(v):
    return str(v).startswith(("Rice", "com.viviatech."))


def _kdeglobals(g, k, v):
    from . import kde
    scheme = kde.kde_read(util.HOME / ".config/kdeglobals").get(("General",), {}).get("ColorScheme", "")
    if _scheme_keys(g, k, v) or (g, k) == (("General",), "ColorSchemeHash"):
        return _is_rice(scheme)
    return (g, k) in ((("General",), "ColorScheme"), (("KDE",), "LookAndFeelPackage")) and _is_rice(v) \
        or (g, k, v) == (("Icons",), "Theme", "Papirus-Rice")


# {file: is this (group, key, raw value) Atom's?}, for the values that follow the wallpaper
ADOPT = {
    "kdeglobals": _kdeglobals,
    "plasmarc": lambda g, k, v: (g, k) == (("Theme",), "name") and _is_rice(v),
    "ksplashrc": lambda g, k, v: (g, k) == (("KSplash",), "Theme") and _is_rice(v),
    "konsolerc": lambda g, k, v: (g, k) == (("Desktop Entry",), "DefaultProfile") and _is_rice(v),
    "kwinrc": lambda g, k, v: g[0] == "Round-Corners" or (g, k) == (("Wayland",), "InputMethod") and "atom-pad-im" in v,
    "kglobalshortcutsrc": lambda g, k, v: g[0] == "services" and len(g) > 1 and g[1].startswith("net.local.rice-"),
}
