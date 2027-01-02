"""Where a setting is kept. A store reads its file (`load`), finds a setting in what it read (`get`: what's written there, None
when nothing is), changes it there (`set`), and writes changes to the file under its lock (`put`). Everywhere else a setting has
one name and one kind of value: what a file calls it is said here."""
import contextlib

from .. import util


def read(data, keys):
    """What's at `keys` in `data`, None when nothing is."""
    for k in keys:
        data = data.get(k) if isinstance(data, dict) else None
    return data


def write(data, keys, v):
    """`v` at `keys` in `data`; None takes it out, with the sections that leaves empty."""
    if v is not None:
        import copy
        for k in keys[:-1]:
            if not isinstance(data.get(k), dict):
                data[k] = {}
            data = data[k]
        data[keys[-1]] = copy.deepcopy(v)
        return
    trail = []
    for k in keys[:-1]:
        trail.append((data, k))
        data = data.get(k)
        if not isinstance(data, dict):
            return
    data.pop(keys[-1], None)
    for at, k in reversed(trail):
        if at[k]:
            break
        del at[k]


class Store:
    """A JSON object in a file. What a kind of store has to say: its lock, load(), save(), and at() where that isn't one key."""
    lock = "rice"
    whole = False           # is every setting of it always there, so one that a step back or a look doesn't have stays as it is?
    SAYS = {}               # {setting: {its value: the file's word for it}}

    def load(self):
        raise NotImplementedError

    def save(self, data):
        raise NotImplementedError

    def at(self, opt, screen):
        """Where `opt` is in the file (on `screen`, a display id; None: everybody's), as the keys to it."""
        return opt.key.split(".")

    def screens(self, data):
        """The screens that have something of their own there."""
        return []

    def get(self, data, opt, screen=None):
        v = read(data, self.at(opt, screen))
        return next((mine for mine, theirs in self.SAYS.get(opt.path, {}).items() if theirs == v), v)

    def set(self, data, opt, screen, v):
        write(data, self.at(opt, screen), self.SAYS.get(opt.path, {}).get(v, v) if isinstance(v, str) else v)

    @contextlib.contextmanager
    def edit(self):
        with util.locked(self.lock):
            data = self.load()
            yield data
            self.save(data)

    def put(self, changes):
        with self.edit() as data:
            for c in changes:
                self.set(data, c.option, c.screen, c.after)


class Settings(Store):
    """settings.json: everybody's at the setting's own path, a screen's own under screens.<display id>."""
    edit = staticmethod(util.edit_settings)

    def load(self):
        return util.settings()

    def at(self, opt, screen):
        return (["screens", screen] if screen else []) + opt.path.split(".")

    def screens(self, data):
        t = data.get("screens")
        return [i for i, e in t.items() if isinstance(e, dict)] if isinstance(t, dict) else []


class Strip(Store):
    """~/.local/state/rice/glimpse.json, which the app drawer of every screen shares and reads live."""
    lock = "strip"
    SAYS = {"strip.look": {"line": "hairline"}, "strip.order": {"name": "alpha"}}

    def load(self):
        v = util.load_json(util.STATE / "glimpse.json", {})
        return v if isinstance(v, dict) else {}

    def save(self, data):
        util.save_json(util.STATE / "glimpse.json", data, indent=1)


class Colours(Store):
    """~/.local/state/rice/overrides.json: the colours picked by hand, {display id: {role: value}}. Only what was picked is there."""

    def load(self):
        from .. import presets
        return presets.overrides()

    def save(self, data):
        from .. import presets
        presets.save_overrides(data)

    def at(self, opt, screen):
        return [screen or "", opt.key]

    def screens(self, data):
        return [i for i, e in data.items() if isinstance(e, dict)]


class Lights(Store):
    """~/.local/state/rice/rgb.json: {keyboard: {...}} (bin/rgb.py, whose watcher writes it too)."""
    lock = "rgb"

    def load(self):
        from .. import presets
        return presets.lights()

    def save(self, data):
        from .. import presets
        util.save_choices(presets.LIGHTS, data)


class _Stores(dict):
    """Loads KDE's stores (kdekeys.py) only when a setting kept by KDE is read or written."""
    _LAZY = frozenset(("kde", "files"))

    def _ensure_kde(self):
        if not dict.__contains__(self, "kde") or not dict.__contains__(self, "files"):
            from . import kdekeys  # noqa: F401

    def __getitem__(self, key):
        if not dict.__contains__(self, key) and key in self._LAZY:
            self._ensure_kde()
        return dict.__getitem__(self, key)

    def get(self, key, default=None):
        if not dict.__contains__(self, key) and key in self._LAZY:
            self._ensure_kde()
        return dict.get(self, key, default)

    def __contains__(self, key):
        return dict.__contains__(self, key) or key in self._LAZY

    def __iter__(self):
        self._ensure_kde()
        return dict.__iter__(self)

    def __len__(self):
        self._ensure_kde()
        return dict.__len__(self)

    def keys(self):
        self._ensure_kde()
        return dict.keys(self)

    def values(self):
        self._ensure_kde()
        return dict.values(self)

    def items(self):
        self._ensure_kde()
        return dict.items(self)


# (and KDE's own: kdekeys.py, loaded lazily by _Stores)
STORES = _Stores({"settings": Settings(), "strip": Strip(), "colours": Colours(), "lights": Lights()})
