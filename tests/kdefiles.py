"""KDE's config files for the tests: kde.kde_set() without KDE's own tool (CI has none), into a throwaway home; what running programs
would be told is only noted."""
from pathlib import Path
from unittest import mock

from atom import kde, kwin, materials, terminals
from atom.options import kdekeys


def kde_set(name, groups, notify=False):
    path = Path(name) if Path(name).is_absolute() else kde.HOME / ".config" / name
    groups = {g if isinstance(g, tuple) else (g,): {k: None if v is None else kde.raw(v) for k, v in ks.items()} for g, ks in groups.items()}
    text = path.read_text() if path.exists() else ""
    new = kde.edit_text(text, groups)
    if new == text:
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(new)
    return True


def stand_in(test, home, ran=lambda name: None):
    """KDE as a new install has it, in `home`; `ran(what)` hears of what would be told to running programs."""
    desks = {0: dict(kdekeys.FILE_KEYS), 1: dict(kdekeys.FILE_KEYS)}

    def folders(write=None):
        for n, values in (write or {}).items():
            desks[int(n)].update(values)
        return {n: dict(v) for n, v in desks.items()}
    kdekeys.Folder._seen = 0.0, None
    kdekeys.KEPT["sounds.volume"].said = None
    for obj, name, value in ((kde, "HOME", Path(home)), (kde, "kde_set", kde_set), (kde, "tell", lambda *s: ran("told")), (kdekeys, "folders", folders),
                             (kdekeys, "system", list), (kdekeys, "tell_volume", lambda v: ran("volume")),
                             (kwin, "effects", lambda *a: ran("effects")), (kwin, "reconfigure", lambda: ran("kwin")),
                             (terminals, "apply_konsole", lambda p: ran("konsole"))):
        test.enterContext(mock.patch.object(obj, name, value))
    return desks
