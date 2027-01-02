"""Reading an add-on's file field by field. A Reader is one object of it: every field is asked for by name and by what it should
be, and what's wrong is written down with its place ("brings[0].options[2].of: should be ..."), so one reading finds it all."""
import math
import os
import re
import unicodedata
from pathlib import Path


def unseen(s):
    """Has it characters nobody sees (one that moves the cursor, ends the line or turns the text round)? Two of them write words."""
    return any(unicodedata.category(c) in ("Cc", "Cf", "Cs", "Zl", "Zp") and c not in "\u200c\u200d" for c in s)


def not_plain(s):
    """Why these words can't be shown as they are; "": they can. (Qt draws tags: a name could be a picture from the network.)"""
    if unseen(s):
        return "has characters in it that can't be seen (a new line is one: it's one paragraph)"
    return "is plain text: <...> isn't" if re.search(r"<[A-Za-z/!]", s) else ""


def shown(s):
    """Text from who knows where, as it can be printed: each of those is a mark."""
    return "".join("\N{REPLACEMENT CHARACTER}" if unseen(c) and c != "\n" else c for c in str(s))


class Reader:
    """`raw`: the object; `at`: its place in the file; `folder`: what its paths start from; `own`: it's one of Atom's.
    `wrong`: what makes it unusable; `notes`: what's only odd (a field nobody knows). Both are the whole file's."""

    def __init__(self, raw, folder, own=False, at="", wrong=None, notes=None):
        self.at, self.folder, self.own = at, Path(folder), own
        self.wrong, self.notes = [] if wrong is None else wrong, [] if notes is None else notes
        self._asked = set()
        if not isinstance(raw, dict):
            self.wrong.append(f"{at or 'it'} should be an object: {{ ... }}")
            raw = {}
        self.raw = raw

    def where(self, key):
        return f"{self.at}.{key}" if self.at else str(key)

    def bad(self, key, why):
        self.wrong.append(f"{self.where(key)}: {why}")

    def has(self, key):
        return self.raw.get(key) is not None

    def _get(self, key, kinds, takes, default):
        self._asked.add(key)
        v = self.raw.get(key)
        if v is None:
            return default
        if not isinstance(v, kinds) or isinstance(v, bool) and bool not in (kinds if isinstance(kinds, tuple) else (kinds,)):
            self.bad(key, f"should be {takes}")
            return default
        return v

    def any(self, key, default=None):
        """Whatever it is."""
        self._asked.add(key)
        v = self.raw.get(key)
        return default if v is None else v

    def text(self, key, default="", like="", takes="", need=False, most=200):
        """A word that isn't for reading aloud: an id, a unit, a version."""
        v = self._get(key, str, takes or "text", None)
        if v is None:
            if need and not self.has(key):
                self.bad(key, "is missing" + (f": {takes}" if takes else ""))
            return default
        v = v.strip()
        if unseen(v):
            self.bad(key, "has characters in it that can't be seen")
            return default
        if like and not re.fullmatch(like, v):
            self.bad(key, f"should be {takes or 'like ' + like}, not {v!r}")
            return default
        if len(v) > most:
            self.bad(key, f"is longer than {most} letters")
            return default
        return v

    def words(self, key, default="", need=False, most=500):
        """What people read: text, or the same in several languages, {"en": ..., "pt": ...} (the English one is needed)."""
        v = self._get(key, (str, dict), "text, or {\"en\": ..., \"pt\": ...}", None)
        if v is None:
            if need and not self.has(key):
                self.bad(key, "is missing")
            return default
        if isinstance(v, dict):
            if not isinstance(v.get("en"), str) or not all(isinstance(x, str) for x in v.values()):
                self.bad(key, "in several languages is {\"en\": ..., \"pt\": ...}, with the English one")
                return default
        if why := next(filter(None, map(not_plain, [v] if isinstance(v, str) else v.values())), ""):
            self.bad(key, why)
            return default
        said = say(v).strip()
        if need and not said:
            self.bad(key, "is empty")
        if len(said) > most:
            self.bad(key, f"is longer than {most} letters")
        return said or default

    def flag(self, key, default=False):
        return self._get(key, bool, "true or false", default)

    def number(self, key, default=0.0, lo=None, hi=None, need=False):
        v = self._get(key, (int, float), "a number", None)
        if v is None or not math.isfinite(v):
            if need and not self.has(key):
                self.bad(key, "is missing: a number")
            return default
        if lo is not None and v < lo or hi is not None and v > hi:
            self.bad(key, f"goes from {lo:g} to {hi:g}" if lo is not None and hi is not None else f"should be at least {lo:g}" if hi is None else f"should be at most {hi:g}")
            return default
        return v

    def one_of(self, key, of, default=None):
        v = self._get(key, str, "one of " + ", ".join(of), None)
        if v is None:
            return default
        if v not in of:
            self.bad(key, f"should be one of {', '.join(of)}" + near(v, of))
            return default
        return v

    def some_of(self, key, of, default=()):
        out = self.texts(key, default)
        for v in [v for v in out if v not in of]:
            self.bad(key, f"{v!r} isn't one of {', '.join(of)}" + near(v, of))
        return tuple(v for v in out if v in of)

    def texts(self, key, default=()):
        """A list of words."""
        v = self._get(key, list, "a list of words: [\"...\"]", None)
        if v is None:
            return tuple(default)
        if not all(isinstance(x, str) and x.strip() for x in v):
            self.bad(key, "should be a list of words: [\"...\"]")
            return tuple(default)
        return tuple(x.strip() for x in v)

    def obj(self, key):
        """The object there as a Reader of its own; None: there's none."""
        self._asked.add(key)
        return None if not self.has(key) else self._in(self.raw[key], self.where(key))

    def each(self, key):
        """The objects of a list, a Reader each."""
        v = self._get(key, list, "a list: [{ ... }]", [])
        return [self._in(x, f"{self.where(key)}[{i}]") for i, x in enumerate(v)]

    def _in(self, raw, at):
        return Reader(raw, self.folder, self.own, at, self.wrong, self.notes)

    def file(self, key, default="", need=False):
        """A file that comes with it, by its path in its folder (None: it names none). One of Atom's own may name any of
        Atom's: "@/bin/thing"."""
        v = self.text(key, default, need=need and not default, most=400)
        return self.path(key, v) if v else None

    def path(self, key, v, there=True):
        base = self.folder
        if self.own and v.startswith("@/"):
            from ..util import ROOT
            base, v = ROOT, v[2:]
        p = base / v
        if not p.resolve().is_relative_to(base.resolve()):
            self.bad(key, "should be a file in its own folder")
            return None
        if there and not p.is_file():
            self.bad(key, f"there's no file {v}")
            return None
        return p

    def done(self):
        """What nobody asked for isn't a field."""
        for k in self.raw:
            if k not in self._asked and not str(k).startswith("//"):
                self.notes.append(f"{self.where(k)}: Atom doesn't know this field" + near(str(k), self._asked))


def near(v, of):
    import difflib
    hit = difflib.get_close_matches(v, [o for o in of if o], 1, 0.6)
    return f" (did you mean {hit[0]}?)" if hit else ""


def language():
    """The person's language, two letters."""
    for k in ("LC_ALL", "LC_MESSAGES", "LANG"):
        if v := os.environ.get(k):
            return v[:2].lower() if v[:1] not in "CP" else "en"
    return "en"


def say(words):
    """What's written in one language, or in the person's of several."""
    return words if isinstance(words, str) else words.get(language()) or words["en"]
