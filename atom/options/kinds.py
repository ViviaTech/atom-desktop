"""What a setting can be. A kind reads a value from a file (`near`: as it's used, None when it makes no sense there), from
what a person types (`parse`: Wrong says what it takes), writes it the same way (`text`), says it in words (`say`), and
describes itself for the shell (`js`)."""
import copy
import json
import math
import re

TRUE, FALSE = ("on", "true", "yes", "1"), ("off", "false", "no", "0")


class Wrong(ValueError):
    """A value a setting can't have; the message says what it takes."""


class Missing(Wrong):
    """A value it could have, but for something that isn't installed; the message says what."""


class Kind:
    empty = ""              # what it is where a manifest doesn't say how it starts

    def near(self, v):
        raise NotImplementedError

    def parse(self, text):
        v = self.near(text)
        if v is None:
            raise Wrong(self.takes())
        return v

    def text(self, v):
        return self.say(v)

    def say(self, v):
        return str(v)

    def takes(self):
        """"on or off": the end of "it's ..." """
        raise NotImplementedError

    def js(self):
        raise NotImplementedError


class Switch(Kind):
    empty = False

    def __init__(self, auto=False):
        self.auto = auto

    def near(self, v):
        if self.auto and v == "auto":
            return v
        return v if isinstance(v, bool) else None

    def parse(self, text):
        s = str(text).strip().lower()
        if self.auto and s in ("auto", "as the bar"):
            return "auto"
        if s not in TRUE + FALSE:
            raise Wrong(self.takes())
        return s in TRUE

    def say(self, v):
        return "auto" if v == "auto" else "on" if v else "off"

    def takes(self):
        return "on, off, or auto" if self.auto else "on or off"

    def js(self):
        return {"kind": "switch"} | ({"auto": True} if self.auto else {})


class Choice(Kind):
    """One of `of`: {value: what it's called}, or a function that gives them (what's installed: faces, icon themes). The shell
    knows some of those itself: `there` is what Atom Prefs calls them ("": it takes any id). `dots`: {value: [colours]} to show
    beside its name. `things`: the kind of thing it is one of, where add-ons bring those (atom/addons)."""

    def __init__(self, of, there="", dots=None, things=""):
        self._of, self.there, self.dots, self.things = of, there, dots or {}, things

    @property
    def fixed(self):
        """Is it the same everywhere, whatever is installed?"""
        return not callable(self._of)

    @property
    def of(self):
        return self._of if self.fixed else self._of()

    @property
    def empty(self):
        return next(iter(self.of), "")

    def near(self, v):
        return v if isinstance(v, str) and v in self.of else None

    def parse(self, text):
        """By its value or by what it's called; the case and the spaces don't matter."""
        bare = lambda s: re.sub(r"[^a-z0-9]", "", str(s).lower())
        if (v := self.near(str(text).strip())) is not None:
            return v
        hit = next((v for v, name in self.of.items() if bare(text) and bare(text) in (bare(name), bare(v))), None)
        if hit is None:
            raise Wrong(self.takes())
        return hit

    def text(self, v):
        return v

    def say(self, v):
        return self.of.get(v, v)

    def takes(self):
        return "one of " + ", ".join(self.of)

    def js(self):
        return {"kind": "choice"} | ({"there": self.there} if self.there else {"of": list(self.of)} if self.fixed else {})


class Installed(Choice):
    """A choice among what's installed that is kept while it isn't there (an icon theme being updated). `lacks(v)`: what `v`
    still needs before it can be picked."""

    def __init__(self, of, lacks=lambda v: ""):
        super().__init__(of)
        self.lacks = lacks

    def near(self, v):
        return v if isinstance(v, str) and v and "/" not in v else None

    def parse(self, text):
        v = next((i for i, name in self.of.items() if str(text).lower() in (i.lower(), name.lower())), None)
        if v is None:
            raise Wrong(self.takes())
        if why := self.lacks(v):
            raise Missing(why)
        return v


class Number(Kind):
    """From `lo` to `hi`, in steps of `step`; `auto`: or "auto", nothing chosen."""

    def __init__(self, lo, hi, step=0.05, unit="", auto=False):
        self.lo, self.hi, self.step, self.unit, self.auto = lo, hi, step, unit, auto
        self.empty = lo
        self.whole = all(float(x).is_integer() for x in (lo, hi, step))

    def near(self, v):
        if self.auto and v == "auto":
            return v
        if isinstance(v, bool) or not isinstance(v, (int, float)) or not math.isfinite(v):
            return None
        v = min(self.hi, max(self.lo, v))
        return round(v) if self.whole else round(float(v), 4)

    def parse(self, text):
        """A number past an end is that end."""
        s = str(text).strip().lower()
        try:
            v = self.near(s if self.auto and s == "auto" else float(s.removesuffix(self.unit.lower()) if self.unit else s))
        except ValueError:
            v = None
        if v is None:
            raise Wrong(self.takes())
        return v

    def text(self, v):
        return str(v) if v == "auto" else f"{v:g}"

    def say(self, v):
        return self.text(v) + (self.unit if v != "auto" else "")

    def takes(self):
        return f"a number from {self.lo:g} to {self.hi:g}" + (", or auto" if self.auto else "")

    def js(self):
        return {"kind": "number", "lo": self.lo, "hi": self.hi, "step": self.step} | ({"auto": True} if self.auto else {})


class Colour(Kind):
    """#rrggbb, or one of the palette's by name (`roles`); "": none of its own; `auto`: or "auto", follows another."""

    def __init__(self, roles=(), auto=False):
        self.roles = tuple(roles)
        self.auto = auto

    def near(self, v):
        s = v.strip().lower() if isinstance(v, str) else None
        return s if s is not None and (s == "" or (self.auto and s == "auto") or s in self.roles or re.fullmatch(r"#[0-9a-f]{6}", s)) else None

    def parse(self, text):
        s = str(text).strip().lower()
        if self.auto and s in ("auto", "as the bar"):
            return "auto"
        return "" if s in ("", "none") or (not self.auto and s == "auto") else super().parse(s)

    def text(self, v):
        return v if v == "auto" else self.say(v)

    def say(self, v):
        return "auto" if v == "auto" else v or "none"

    def takes(self):
        return ", ".join([*self.roles, "#rrggbb"] + (["auto"] if self.auto else [])) + " or none"

    def js(self):
        return {"kind": "colour", "roles": list(self.roles)} | ({"auto": True} if self.auto else {})


class Text(Kind):
    """A few words. `like`: a pattern the whole of it has to match."""

    def __init__(self, like="", takes="a few words"):
        self.like, self._takes = like, takes

    def near(self, v):
        return v.strip() if isinstance(v, str) and (not self.like or re.fullmatch(self.like, v.strip())) else None

    def text(self, v):
        return v

    def say(self, v):
        return v or "none"

    def takes(self):
        return self._takes

    def js(self):
        return {"kind": "text"}


class Font(Text):
    """A family of fonts, by its name. One that isn't installed stays chosen (something near it stands in)."""

    def __init__(self, mono=False):
        super().__init__("[^/,]+", "the name of a font that's installed")
        self.mono = mono

    def parse(self, text):
        from .. import fonts
        v = next((f for f in fonts.families() if f.lower() == str(text).strip().lower()), None)
        if v is None:
            raise Wrong(self.takes())
        return v

    def js(self):
        return {"kind": "font"} | ({"mono": True} if self.mono else {})


class Hour(Text):
    """A time of the day, "18:30"."""
    empty = "18:00"

    def __init__(self):
        super().__init__(r"([01]\d|2[0-3]):[0-5]\d", "a time of the day, such as 18:30")

    def near(self, v):
        v = f"0{v}" if isinstance(v, str) and re.fullmatch(r"\d:\d\d", v) else v
        return super().near(v)

    def js(self):
        return {"kind": "hour"}


class Spot(Kind):
    """Where something stands on a screen: "auto", or {"at": one of nine spots, "x", "y"}: how far from there, in design pixels
    (atom/spots.py unit()), so it stands the same on a bigger screen. Off an edge that's inwards, off the middle right and down."""
    empty = "auto"
    AT = ("top left", "top", "top right", "left", "middle", "right", "bottom left", "bottom", "bottom right")
    FAR = 4000

    @staticmethod
    def rest(at):
        """How far from there it stands where nobody says: clear of the edges, the top strip and the taskbar."""
        return {"at": at, "x": 80 if "left" in at or "right" in at else 0, "y": 70 if "top" in at else 110 if "bottom" in at else 0}

    def near(self, v):
        if v == "auto":
            return v
        if not isinstance(v, dict) or v.get("at") not in self.AT:
            return None
        far = [v.get(k, self.rest(v["at"])[k]) for k in "xy"]
        if any(isinstance(n, bool) or not isinstance(n, (int, float)) or not math.isfinite(n) for n in far):
            return None
        return {"at": v["at"]} | {k: round(max(-self.FAR, min(self.FAR, n))) for k, n in zip("xy", far)}

    def parse(self, text):
        """"bottom right", or "bottom right 48 90" with how far from there."""
        if isinstance(text, dict):
            return super().parse(text)
        words = re.findall(r"[a-z]+|-?\d+(?:\.\d+)?", str(text).lower().replace("center", "middle").replace("centre", "middle"))
        said, far = {w for w in words if w.isalpha()}, [float(w) for w in words if not w.isalpha()]
        if said == {"auto"} and not far:
            return "auto"
        at = next((a for a in self.AT if set(a.split()) == (said - {"middle"} or said)), None)
        if at is None or len(far) not in (0, 2):
            raise Wrong(self.takes())
        return self.near({"at": at} | dict(zip("xy", far)))

    def text(self, v):
        return v if v == "auto" else f"{v['at']} {v['x']} {v['y']}"

    def say(self, v):
        return "where it's calm" if v == "auto" else v["at"]

    def takes(self):
        return f"auto, or one of {', '.join(self.AT)}, with how far from there if you like (bottom right 48 90)"

    def js(self):
        return {"kind": "spot", "far": self.FAR, "rest": {at: [self.rest(at)["x"], self.rest(at)["y"]] for at in self.AT}}


class Data(Kind):
    """A list or an object only Atom's own code writes: `like` is an empty one."""

    def __init__(self, like):
        self.like = self.empty = like

    def near(self, v):
        return copy.deepcopy(v) if isinstance(v, type(self.like)) else None

    def parse(self, text):
        try:
            v = json.loads(text) if isinstance(text, str) else text
        except ValueError:
            v = None
        return super().parse(v)

    def say(self, v):
        return json.dumps(v, ensure_ascii=False)

    def takes(self):
        return "a list, as JSON" if isinstance(self.like, list) else "an object, as JSON"

    def js(self):
        return {"kind": "list" if isinstance(self.like, list) else "object"}
