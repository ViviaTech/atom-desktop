"""The settings KDE keeps itself: which keys of which of its files each of them is, both ways between those and the setting's value,
and the two stores that read and write them (stores.py). KDE's own pages keep working: what's changed there shows here.

    KEPT[path]      a Kept: now(files) is the setting as KDE has it (never nothing: what KDE does with no key counts), put(files, v)
                    changes its keys. Files reads KDE's files the way KDE does (a person's own, then the global theme's, then the
                    system's) and saves through kde.kde_set(), which only writes what differs and keeps it on record for an uninstall
    Kde             the store of those; Folder is the one of the desktop's files, which are each screen's own and Plasma's to change
    MIRROR          ~/.local/state/rice/kde.json: all of them as they are, for the shell, which can't read KDE's files. Written after
                    every change and whenever a page asks what there is (mirror())

A new one: a line in table.py (store="kde") and one in KEPT."""
import functools
import json
import re
import time
from pathlib import Path

from .. import kde, tokens, util
from .stores import STORES, Store

ATOM_SPLASH = "com.viviatech.rice"
EVENTS = Path("/usr/share/knotifications6")
CORNER = tokens.TOKENS["radius"]["md"]


def system():
    """Where KDE looks after ~/.config, in its order."""
    return [kde.HOME / ".config/kdedefaults", Path("/etc/xdg")]


class Files:
    """KDE's files, read once, and what's to be changed in them."""

    def __init__(self):
        self._read, self._new = {}, {}

    def own(self, file):
        if file not in self._read:
            self._read[file] = [kde.kde_read(d / file) for d in (kde.HOME / ".config", *system())]
        return self._read[file]

    def get(self, file, group, key):
        """The key's value as KDE sees it, raw; None when nobody wrote one."""
        group = group if isinstance(group, tuple) else (group,)
        if (v := self._new.get(file, {}).get(group, {}).get(key)) is not None:
            return v
        return next((v for f in self.own(file) if (v := f.get(group, {}).get(key)) is not None), None)

    def set(self, file, group, key, v):
        self._new.setdefault(file, {}).setdefault(group if isinstance(group, tuple) else (group,), {})[key] = v

    def save(self):
        """Into the files, telling the programs that listen."""
        for file, groups in self._new.items():
            kde.kde_set(file, {g: {k: v for k, v in ks.items() if v != self.get_written(file, g, k)} for g, ks in groups.items()}, notify=True)
        self._new = {}

    def get_written(self, file, group, key):
        return next((v for f in self.own(file) if (v := f.get(group, {}).get(key)) is not None), None)


class Kept:
    """A setting in `keys` ([(file, group, key)]): `read(what they say, raw or None) -> value`, `write(value, what they say) -> what
    they'll say` (None in it: that one stays)."""

    def __init__(self, keys, read, write):
        self.keys, self.read, self.write = keys, read, write

    def now(self, files):
        try:
            return self.read(*(files.get(*k) for k in self.keys))
        except (ValueError, IndexError):        # (nonsense in KDE's file: as if there were nothing)
            return self.read(*(None for _ in self.keys))

    def put(self, files, v):
        for k, new in zip(self.keys, self.write(v, *(files.get(*k) for k in self.keys))):
            if new is not None:
                files.set(*k, new)


def _bool(raw, fallback):
    return fallback if raw is None else raw.strip().lower() in ("true", "1", "on", "yes")


def flag(file, group, key, fallback):
    return Kept([(file, group, key)], lambda v: _bool(v, fallback), lambda v, _: [str(v).lower()])


def plain(file, group, key, fallback):
    kind = type(fallback)
    return Kept([(file, group, key)], lambda v: fallback if not v else kind(float(v)) if kind is int else kind(v), lambda v, _: [str(v)])


# ---------------------------------------------------------------- fonts: "Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1" (QFont's own words)
NOTO = "Noto Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
FONTS = [("kdeglobals", "General", k) for k in ("font", "menuFont", "toolBarFont", "smallestReadableFont")] + [("kdeglobals", "WM", "activeFont")]
FIXED = ("kdeglobals", "General", "fixed")


def _font(raw, family=None, size=None):
    f = (raw or NOTO).split(",")
    if family and family != f[0]:
        f = [family, *f[1:16]]              # (the style's name after those is the old font's)
    if size:
        f[1] = f"{size:g}"
    return ",".join(f)


def first_fonts():
    """Atom's fonts, where nobody has chosen any yet (a new install)."""
    files = Files()
    for path, keys in (("fonts.ui", FONTS), ("fonts.mono", [FIXED])):
        if files.get(*keys[0]) is None:
            KEPT[path].put(files, tokens.TOKENS["font"]["ui" if path == "fonts.ui" else "mono"])
    files.save()


def _smaller(size):
    return max(6, size - 2)


_family = Kept(FONTS, lambda f, *_: _font(f).split(",")[0], lambda v, *was: [_font(w, v) for w in was])
_fixed = Kept([FIXED], lambda f: (f or "Hack").split(",")[0], lambda v, was: [_font(was, v)])
_size = Kept([*FONTS, FIXED], lambda f, *_: max(1.0, float(_font(f).split(",")[1])),
             lambda v, *was: [_font(w, size=_smaller(v) if k[2] == "smallestReadableFont" else v) for k, w in zip([*FONTS, FIXED], was)])


# ---------------------------------------------------------------- sounds: each moment is an event of a program's, which says what it does
# moment -> [(whose, its event, the sound where the event names none)]
MOMENTS = {
    "login": [("plasma_workspace", "startkde", "desktop-login")],
    "logout": [("plasma_workspace", "exitkde", "desktop-logout")],
    "plugged": [("powerdevil", "pluggedin", "power-plug")],
    "unplugged": [("powerdevil", "unplugged", "power-unplug")],
    "device": [("plasma_workspace", "deviceAdded", "device-added"), ("plasma_workspace", "deviceRemoved", "device-removed")],
    "trash": [("plasma_workspace", "Trash: emptied", "trash-empty")],
    "error": [("plasma_workspace", e, "dialog-error") for e in ("warning", "fatalerror", "messageCritical", "printerror")],
    "battery": [("powerdevil", "lowbattery", "battery-caution"), ("powerdevil", "criticalbattery", "battery-low")],
    "shot": [("spectacle", "newScreenshotSaved", "camera-shutter")],
}


@functools.cache
def _event(app, event):
    """{key: value} of what `app` itself does at `event`."""
    return kde.kde_read(EVENTS / f"{app}.notifyrc").get((f"Event/{event}",), {})


def _moment(events):
    keys = [(f"{app}.notifyrc", f"Event/{e}", k) for app, e, _ in events for k in ("Action", "Sound")]
    does = lambda raw, app, e: [a for a in (_event(app, e).get("Action", "") if raw is None else raw).split("|") if a and a != "None"]

    def read(*raws):
        return any("Sound" in does(raws[2 * i], app, e) for i, (app, e, _) in enumerate(events))

    def write(v, *raws):
        out = []
        for i, (app, e, name) in enumerate(events):
            now = does(raws[2 * i], app, e)
            then = [*(["Sound"] if v else []), *(a for a in now if a != "Sound")]
            out += [None if ("Sound" in now) == v else "|".join(then) or "None",
                    name if v and not (raws[2 * i + 1] or _event(app, e).get("Sound")) else None]
        return out
    return Kept(keys, read, write)


class Loud:
    """How loud they are: a volume of its own, which the sound server keeps for whatever plays as a notification."""
    ROLE = "restore.stream.Output/Audio.media.role:Notification"
    FILE = ".local/state/wireplumber/stream-properties"

    def __init__(self):
        self.said = None

    def now(self, files):
        if self.said is not None:
            return self.said
        hit = re.search(r"media\.role:Notification=(\{.*\})", util.text(kde.HOME / self.FILE))
        try:
            v = json.loads(hit[1]) if hit else {}
            loud = 0 if v.get("mute") else max(v.get("channelVolumes") or [1]) * v.get("volume", 1)
            return round(min(1, max(0, loud)) ** (1 / 3) * 100)     # (the sound server counts in power; ears and sliders don't)
        except (ValueError, TypeError):
            return 100

    def put(self, files, v):
        self.said = v
        tell_volume(v)


def tell_volume(v):
    loud = round((v / 100) ** 3, 6)
    util.run("pw-metadata", "-n", "route-settings", "0", Loud.ROLE,
             json.dumps({"volume": 1.0, "mute": v == 0, "volumes": [loud, loud], "channels": ["FL", "FR"]}), "Spa:String:JSON", quiet=True)


# ---------------------------------------------------------------- motion
def _on(effect):
    return ("kwinrc", "Plugins", f"{effect}Enabled")


def one_of(ways, start):
    """One of `ways` ({value: the KWin effect that does it, "": none of them}). `start`: the one KWin has on by itself."""
    fx = [e for e in ways.values() if e]

    def read(*raws):
        on = {e for e, raw in zip(fx, raws) if _bool(raw, e == start)}
        return next((v for v, e in ways.items() if e in on), next((v for v, e in ways.items() if not e), next(iter(ways))))
    return Kept([_on(e) for e in fx], read, lambda v, *_: [str(ways[v] == e).lower() for e in fx])


def _minimize():
    """Atom's own window effect fades them out where neither of KWin's two is on."""
    by = one_of(MINIMIZE, "squash")
    return Kept([*by.keys, ("kwinrc", "Effect-rice_window", "Fades")], lambda lamp, squash, _: by.read(lamp, squash),
                lambda v, *_: [*by.write(v), str(v == "fade").lower()])


MINIMIZE = {"island": "magiclamp", "shrink": "squash", "fade": ""}
MOVING = {"none": "", "see": "translucency", "wobble": "wobblywindows"}
DESKS = {"slide": "slide", "fade": "fadedesktop", "none": ""}
EFFECTS = {"motion.minimize": MINIMIZE, "motion.move": MOVING, "motion.desks": DESKS, "pointer.shake": {True: "shakecursor", False: ""}}


def _speed(raw):
    f = float(raw) if raw else 1.0
    return 0.0 if f <= 0 else min(2.0, round(1 / f, 2))


# ---------------------------------------------------------------- windows' frames
LEFT, RIGHT = ("kwinrc", "org.kde.kdecoration2", "ButtonsOnLeft"), ("kwinrc", "org.kde.kdecoration2", "ButtonsOnRight")
THREE = {"left": "XIA", "right": "IAX"}
_buttons_now = lambda left, right: (left if left is not None else "MS", right if right is not None else "HIAX")


def _side(left, right):
    return "left" if "X" in _buttons_now(left, right)[0] else "right"


def _which(left, right):
    return "three" if set("IA") & set("".join(_buttons_now(left, right))) else "close"


def _buttons(side, which, left, right):
    """The buttons on `side`, all `which` of them; the others a person has there stay on theirs."""
    l, r = ([b for b in s if b not in "IAX"] for s in _buttons_now(left, right))
    mine = [b for b in THREE[side] if which == "three" or b == "X"]
    return ["".join(mine + l if side == "left" else l), "".join(r + mine if side == "right" else r)]


KLASSY = "klassy/klassyrc"
BARS = {"slim": 1, "normal": 4}
_bar = Kept([("kwinrc", "org.kde.kdecoration2", "NoPlugin"), (KLASSY, "TitleBarSpacing", "TitleBarTopMargin"), (KLASSY, "TitleBarSpacing", "TitleBarBottomMargin")],
            lambda no, top, _: "none" if _bool(no, False) else "slim" if top and float(top) < 3 else "normal",
            lambda v, *_: [str(v == "none").lower(), *([None, None] if v == "none" else [str(BARS[v])] * 2)])
_corners = Kept([("kwinrc", "Round-Corners", "Size"), ("kwinrc", "Round-Corners", "InactiveCornerRadius"), (KLASSY, "Windeco", "WindowCornerRadius")],
                lambda size, *_: round(float(size)) if size else CORNER, lambda v, *_: [str(v)] * 3)
_shadow = Kept([(KLASSY, "ShadowStyle", "ShadowStrengthActive"), (KLASSY, "ShadowStyle", "ShadowStrengthInactive")],
               lambda a, _: round(float(a) / 2.55) if a else 90, lambda v, *_: [str(round(v * 2.55)), str(round(v * 1.66))])

# ---------------------------------------------------------------- going through the windows (Alt+Tab): KWin runs whichever this names
TABS = ("kwinrc", "TabBox")
SWITCHERS = {"cards": "atom_cards", "names": "atom_names"}          # (kwin/*); any other is KDE's
_switcher = Kept([(*TABS, "LayoutName")], lambda name: next((v for v, i in SWITCHERS.items() if i == name), "kde"),
                 lambda v, was: [SWITCHERS.get(v) or (None if was and was not in SWITCHERS.values() else "thumbnail_grid")])


def first_switcher(dry=False):
    """Atom's window switcher, where nobody has chosen one yet. Was that so?"""
    files = Files()
    if files.get(*TABS, "LayoutName") is not None:
        return False
    if not dry:
        KEPT["switcher.shows"].put(files, "cards")
        files.save()
    return True


# ---------------------------------------------------------------- the evening
WHEN = {"times": "Times", "sun": "Location"}
WARMEST, COOLEST = 2000, 6000                   # kelvin at 100% and at 0%
_night = Kept([("kwinrc", "NightColor", "Active"), ("kwinrc", "NightColor", "Mode"), ("knighttimerc", "General", "Source")],
              lambda on, mode, by: "never" if not _bool(on, False) else "always" if (mode or "DarkLight") == "Constant" else "times" if by == "Times" else "sun",
              lambda v, *_: [str(v != "never").lower(), None if v == "never" else "Constant" if v == "always" else "DarkLight", WHEN.get(v)])
_warmth = Kept([("kwinrc", "NightColor", "NightTemperature")], lambda t: round(max(0, min(100, (COOLEST - (float(t) if t else 4500)) / 40))),
               lambda v, _: [str(COOLEST - round(v * 40))])


def _hour(key, start):
    return Kept([("knighttimerc", "Times", key)], lambda t: (t or start)[:5], lambda v, _: [f"{v}:00"])


# ---------------------------------------------------------------- while it starts
def _splash(theme, engine):
    return "none" if engine == "none" or theme == "None" else "atom" if theme == ATOM_SPLASH else "kde"


def _decorations():
    return [d / "org.kde.kdecoration3" for d in (Path("/usr/lib/qt6/plugins"), Path("/usr/lib64/qt6/plugins"), *Path("/usr/lib").glob("*-linux-gnu/qt6/plugins"))]


def frames():
    """What can draw the windows' frames, {its library: its name}."""
    found = {f.stem: f.stem.rpartition(".")[2] for d in _decorations() if d.is_dir() for f in d.glob("*.so")}
    return {i: n[:1].upper() + n[1:] for i, n in sorted(found.items()) if "aurorae" not in i}


_frame = Kept([("kwinrc", "org.kde.kdecoration2", "library"), ("kwinrc", "org.kde.kdecoration2", "theme")], lambda lib, _: lib or "org.kde.breeze",
              lambda v, *_: [v, (n := v.rpartition(".")[2])[:1].upper() + n[1:]])

KEPT = {
    "fonts.ui": _family, "fonts.mono": _fixed, "fonts.size": _size,
    "sounds.on": flag("kdeglobals", "Sounds", "Enable", True), "sounds.set": plain("kdeglobals", "Sounds", "Theme", "ocean"), "sounds.volume": Loud(),
    "sounds.level": flag("plasmaparc", "General", "AudioFeedback", True), **{f"sounds.{m}": _moment(e) for m, e in MOMENTS.items()},
    "pointer.theme": plain("kcminputrc", "Mouse", "cursorTheme", "breeze_cursors"), "pointer.size": plain("kcminputrc", "Mouse", "cursorSize", 24),
    "pointer.shake": flag("kwinrc", "Plugins", "shakecursorEnabled", True),
    "motion.speed": Kept([("kdeglobals", "KDE", "AnimationDurationFactor")], _speed, lambda v, _: ["0" if v == 0 else f"{1 / v:.4g}"]),
    "motion.open": plain("kwinrc", "Effect-rice_window", "Style", "grow"),
    "motion.minimize": _minimize(), "motion.move": one_of(MOVING, ""), "motion.desks": one_of(DESKS, "slide"),
    "windows.frame": _frame, "windows.bar": _bar, "windows.side": Kept([LEFT, RIGHT], _side, lambda v, l, r: _buttons(v, _which(l, r), l, r)),
    "windows.buttons": Kept([LEFT, RIGHT], _which, lambda v, l, r: _buttons(_side(l, r), v, l, r)), "windows.corners": _corners, "windows.shadow": _shadow,
    "switcher.shows": _switcher, "switcher.all": Kept([(*TABS, "MultiScreenMode")], lambda v: str(v or 0) != "1", lambda v, _: [str(int(not v))]),
    "osd.on": flag("plasmarc", "OSD", "Enabled", True),
    "notices.stay": Kept([("plasmanotifyrc", "Notifications", "PopupTimeout")], lambda ms: max(2, min(20, round(float(ms) / 1000))) if ms else 6, lambda v, _: [str(v * 1000)]),
    "clipboard.keeps": plain("klipperrc", "General", "MaxClipItems", 20), "clipboard.pictures": flag("klipperrc", "General", "SaveImages", False),
    "night.light": _night, "night.warmth": _warmth, "night.from": _hour("SunsetStart", "18:00"), "night.until": _hour("SunriseStart", "06:00"),
    "apps.style": Kept([("kdeglobals", "KDE", "widgetStyle")], lambda v: (v or "breeze").capitalize() if (v or "breeze").isalpha() and (v or "breeze").islower() else v, lambda v, _: [v]),
    "login.splash": Kept([("ksplashrc", "KSplash", "Theme"), ("ksplashrc", "KSplash", "Engine")], _splash,
                         lambda v, *_: [{"atom": ATOM_SPLASH, "none": "None", "kde": "org.kde.breeze.desktop"}[v], "none" if v == "none" else "KSplashQML"]),
}


class Kde(Store):
    """The settings in KEPT, {path: value}, whatever file of KDE's each is in."""
    lock = "kde"
    whole = True                # (each always says something: one a step or a look doesn't have was no setting then, and stays as it is)

    def load(self):
        files = Files()
        return {path: k.now(files) for path, k in KEPT.items()}

    def get(self, data, opt, screen=None):
        return data.get(opt.path)

    def set(self, data, opt, screen, v):
        data[opt.path] = opt.default if v is None else v

    def put(self, changes):
        with util.locked(self.lock):
            files = Files()
            for c in changes:
                KEPT[c.option.path].put(files, c.after)
            files.save()
        mirror()


# ---------------------------------------------------------------- the desktop's files: Plasma's folder view, on each screen
FILES = {                       # setting -> its key there, and both ways
    "files.show": ("filterMode", lambda v: str(v) != "2", lambda v: 0 if v else 2),
    "files.size": ("iconSize", int, int),
    "files.order": ("sortMode", lambda v: {"1": "name", "2": "size", "3": "kind", "4": "newest"}.get(str(v), "hand"),
                    lambda v: {"hand": 0, "name": 1, "size": 2, "kind": 3, "newest": 4}[v]),
    "files.across": ("arrangement", lambda v: "columns" if str(v) == "1" else "rows", lambda v: int(v == "columns")),
    "files.gap": ("labelWidth", lambda v: ("close", "normal", "wide")[int(v)], lambda v: ("close", "normal", "wide").index(v)),
    "files.names": ("textLines", lambda v: int(v) > 0, lambda v: 2 if v else 0),
    "files.locked": ("locked", lambda v: str(v).lower() == "true", bool),
}
FILE_KEYS = {k: d for k, d in (("filterMode", 0), ("iconSize", 3), ("sortMode", 0), ("arrangement", 0), ("labelWidth", 1), ("textLines", 2), ("locked", False))}


def folders(write=None):
    """Each screen's folder view as it is, {Plasma's screen: {key: value}}, after `write` (the same) is done to them."""
    from .. import panel
    return {int(n): v for n, v in json.loads(panel.shell(util.script("files", keys=FILE_KEYS, write=write or {})) or "{}").items()}


class Folder(Store):
    """{display id: {path: value}} of the desktop's files."""
    lock = "kde"
    whole = True
    _seen = (0.0, None)         # (it's a question to Plasma: asked once for what one command does)

    def _screens(self):
        from .. import screens
        return {s["screen"]: s["id"] for s in screens.screens()}

    def load(self, ss=None):
        at, was = Folder._seen
        if was is None or time.monotonic() - at > 2:
            try:
                ids = {s["screen"]: s["id"] for s in ss} if ss is not None else self._screens()
                has = folders()
            except Exception as e:              # (no plasmashell to ask, or no folder view on its desktops)
                util.log("the desktop's files: %s", e)
                ids, has = {}, {}
            was = {ids[n]: {p: read(v[k]) for p, (k, read, _) in FILES.items()} for n, v in has.items() if n in ids}
            Folder._seen = time.monotonic(), was
        return json.loads(json.dumps(was))

    def screens(self, data):
        return list(data)

    def get(self, data, opt, screen=None):
        return (data.get(screen) or {}).get(opt.path)

    def set(self, data, opt, screen, v):
        if screen in data:
            data[screen][opt.path] = opt.default if v is None else v

    def put(self, changes):
        at, todo = {i: n for n, i in self._screens().items()}, {}
        for c in changes:
            key, _, write = FILES[c.option.path]
            if c.screen in at:
                todo.setdefault(str(at[c.screen]), {})[key] = write(c.after)
        with util.locked(self.lock):
            folders(todo)
        Folder._seen = 0.0, None
        mirror()


MIRROR = "kde.json"


def mirror(ss=None):
    """What the shell reads of all this. Returns it."""
    v = STORES["kde"].load() | {"screens": STORES["files"].load(ss)}
    file = util.STATE / MIRROR
    if util.load_json(file) != v:
        util.save_json(file, v, indent=1)
    return v


STORES |= {"kde": Kde(), "files": Folder()}
