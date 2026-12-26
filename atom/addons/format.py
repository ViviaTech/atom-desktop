"""addon.json: what an add-on says of itself, read and checked. Atom's own things have the same file (docs/ADDONS.md is the
format for whoever makes one).

    {"format": 1, "id": "marta.tides", "name": "Tides", "version": "1.2", "by": "Marta R.", "atom": "2.0",
     "line": "The sea at your harbour.", "options": [...], "brings": [{"kind": "face", ...}]}

A thing goes by its add-on's id where the two are called the same ("marta.tides" brings "tides"), else by both:
"marta.sea/tides". That's its name in the settings, in commands and in the taskbar's layout."""
import json
import re
from dataclasses import dataclass, field, replace
from pathlib import Path

from ..options.kinds import Choice, Colour, Data, Number, Switch, Text
from ..options.table import ALL, DESK, Option, things_of
from ..util import ROOT
from .kinds import KINDS
from .reader import Reader, not_plain, shown

FORMAT = 1
FILE = "addon.json"
OWN_ID, ID = r"[a-z][a-z0-9_-]{0,31}", r"[a-z][a-z0-9-]{0,31}\.[a-z][a-z0-9-]{0,31}"
THING = r"[a-z][a-z0-9_-]{0,31}"
HOOKS = ("enable", "disable", "install", "uninstall", "doctor")
SEEN = ("bar", "button", "widget", "figure", "strip", "panel")


class Bad(ValueError):
    """An add-on that can't be used; `wrong` is every reason."""

    def __init__(self, wrong):
        self.wrong = [shown(w) for w in wrong]
        super().__init__("; ".join(self.wrong))


@dataclass(frozen=True)
class Need:
    """Something the machine has to have: one Atom looks for itself (caps.py), or a program or a path in the home."""
    id: str
    name: str = ""
    commands: tuple = ()
    paths: tuple = ()


@dataclass(eq=False)
class Thing:
    addon: "Addon" = field(repr=False)
    kind: str
    id: str
    name: str
    line: str = ""
    icon: str = ""
    words: str = ""
    file: Path | None = None
    more: dict = field(default_factory=dict)
    options: tuple = ()

    @property
    def key(self):
        """What the settings and the commands call it."""
        return named(self.addon.id, self.id)

    @property
    def package(self):
        """The Plasma widget (its folder) that comes with a taskbar widget; None: it's one that's there already."""
        if (d := self.addon.place / "plasmoid").joinpath("metadata.json").is_file():
            return d
        d = ROOT / "plasmoids" / self["widget"]
        return d if self.addon.own and (d / "metadata.json").is_file() else None

    @property
    def runs(self):
        """What it can do: "code", "shader" or "data"."""
        return (self.file and KINDS[self.kind].with_file) or KINDS[self.kind].runs

    @property
    def keeps(self):
        """Do the settings have its options (else what wears it keeps them: a taskbar, its style's)?"""
        return bool(KINDS[self.kind].keeps)

    def __getitem__(self, k):
        return self.more[k]


@dataclass(eq=False)
class Addon:
    id: str
    name: str
    folder: Path
    own: bool                   # Atom's: it comes with this copy
    line: str = ""
    icon: str = ""
    accent: str = ""
    words: str = ""
    by: str = ""
    version: str = ""
    atom: str = ""              # the Atom it was made for
    page: str = ""              # where its maker has it
    picture: Path | None = None
    needs: tuple = ()           # Needs, or tuples of them (any one will do)
    options: tuple = ()
    things: tuple = ()
    setup: Path | None = None
    hooks: tuple = ()
    colours: dict = field(default_factory=dict)
    packages: dict = field(default_factory=dict)
    settings_page: str = ""     # Atom Settings' own page for it (Atom's only)
    core: bool = False          # one of Atom's features, not an extra
    always: bool = False        # part of Atom: it can't be turned off
    starts: bool | None = None  # on or off until somebody chooses; None: on where what it needs is there
    order: int = 100
    desk: bool = False          # it changes the desktop itself (what's in the screens' palettes) without bringing a thing to it
    notes: tuple = ()           # what's odd in its file
    at: Path | None = None      # where links to it go, when that isn't `folder` (an added one's copy changes with its version)
    held: str = ""              # why an added one isn't used, whatever its switch says (store.py)

    def of(self, kind):
        return [t for t in self.things if t.kind == kind]

    @property
    def tier(self):
        return "user" if not self.own else "native" if self.core else "optional"

    @property
    def place(self):
        return self.at or self.folder

    @property
    def widget(self):
        """The Plasma widget it puts on the taskbar; "": none."""
        return next((t["widget"] for t in self.of("bar")), "")

    @property
    def slot(self):
        return next((t["slot"] for t in self.of("bar")), "")

    @property
    def units(self):
        """Every unit it has: {its name: what this machine has to have for it, None for the ones the others start}."""
        of = self.of("service")
        return {u: t["needs"] for t in of for u in t["units"]} | {u: None for t in of for u in t["starts"]}

    @property
    def unit_files(self):
        """Where the files of the units it says it has are: in its own folder, one of Atom's features' in the repo's."""
        places = [self.place / "systemd"] + [ROOT / "systemd"] * self.own
        return [f for u in sorted(self.units) if (f := next((d / u for d in places if (d / u).is_file()), None))]

    def option(self, oid):
        """One of its own options, by its short name."""
        return next((o for o in self.options if o.path == f"modules.{self.id}.config.{oid}"), None)

    @property
    def seen(self):
        """Is there something of it to see on the desk? (Then a change of it is one to come back from.)"""
        return self.desk or any(t.kind in SEEN for t in self.things)

    @property
    def runs(self):
        """The most it can do: "code", "shader" or "data"."""
        all_ = {t.runs for t in self.things} | ({"code"} if self.setup or self.extras else set())
        return next((r for r in ("code", "shader") if r in all_), "data")

    @property
    def extras(self):
        """The QML modules of its own that its things import: qml/<Name>/ with a qmldir."""
        return sorted(q.parent for q in (self.place / "qml").glob("*/qmldir"))


def named(addon, thing):
    return addon if thing == addon.rpartition(".")[2] else f"{addon}/{thing}"


# ---------------------------------------------------------------- an option
def _kind(r, t):
    if t == "switch":
        return Switch()
    if t == "choice":
        of = r.any("of")
        if not isinstance(of, dict) or not of or not all(isinstance(v, str) and not not_plain(k + v) for k, v in of.items()):
            r.bad("of", "should be what it can be, each with its name: {\"soft\": \"Soft\", \"round\": \"Round\"}")
            of = {"": ""}
        dots = r.any("dots", {})
        if not isinstance(dots, dict) or any(k not in of or not isinstance(v, list) for k, v in dots.items()):
            r.bad("dots", "should be the colours beside a choice: {\"soft\": [\"#aabbcc\"]}")
            dots = {}
        return Choice(dict(of), dots=dots)
    if t == "thing":            # (on the desktop, only what's made for it)
        of = r.one_of("of", list(KINDS))
        if not of:
            r.bad("of", "should be the kind of thing it is one of: \"face\"")
        return Choice(things_of(of, lambda t: "desktop" in t.more.get("where", ("desktop",))), things=of)
    if t == "number":
        lo, hi = r.number("min", 0, need=True), r.number("max", 1, need=True)
        step = r.number("step", 1 if float(lo).is_integer() and float(hi).is_integer() and hi - lo >= 4 else (hi - lo) / 20 or 1)
        if not lo < hi:
            r.bad("min", "should be below \"max\"")
            hi = lo + 1
        if not 0 < step <= hi - lo:
            r.bad("step", "should be above 0 and at most what lies between \"min\" and \"max\"")
            step = hi - lo
        return Number(lo, hi, step, r.text("unit"))
    if t == "colour":
        return Colour(r.texts("roles", ("surface", "accent", "primary", "tertiary")))
    if t == "data":
        return Data([] if isinstance(r.any("default"), list) else {})
    return Text()


TYPES = ("switch", "choice", "thing", "number", "text", "colour", "data")
SHOWN = ("switch", "choice")        # what the Customize page draws of a module's look; any other type is on its page in Atom Settings


def options(r, key="options", at="", part="", said="", applies="", whose=ALL, given=()):
    """The options a list of a manifest declares, and those it has anyway (`given`). `at`: what goes before each one's id in the
    settings."""
    out, seen, has = [], set(), {g.path for g in given}
    for o in r.each(key):
        oid = o.text("id", like=r"[A-Za-z][A-Za-z0-9_]{0,31}", takes="a word of letters, digits and _", need=True)
        t = o.one_of("type", TYPES, "switch")
        kind = _kind(o, t)
        first = o.any("default")
        if t == "thing":        # (which there are isn't known yet: this is where they're read)
            default = o.text("default", need=True)
        else:
            default = kind.empty if first is None else kind.near(first)
            if default is None or t == "number" and default != first and first is not None:
                o.bad("default", f"should be {kind.takes()}, not {first!r}")
                default = kind.empty
        name, look = o.words("name", oid), o.flag("look") and t in SHOWN
        extra = dict(group=o.words("group"), hidden=o.flag("hidden"), hint=o.words("hint"), look=look)
        line, words = o.words("line"), o.words("words")
        o.done()
        if not oid:
            continue
        if oid in seen:
            o.bad("id", f"{oid!r} is there twice")
            continue
        if oid in has:
            o.bad("id", f"every one of its kind has {oid!r} already: call it something else")
            continue
        seen.add(oid)
        out.append(Option(oid, kind, default, name, line, words=words, **extra))
    return tuple(replace(o, path=f"{at}.{o.path}" if at else o.path, said=f"{said}: {o.name}" if said else "", whose=whose, part=part, applies=applies) for o in (*out, *given))


# ---------------------------------------------------------------- the whole of it
def _need(r, x, i):
    """A word, or an object that says how it's found."""
    if isinstance(x, str) and x.strip():
        from ..caps import KNOWN
        if x.strip() not in KNOWN:
            r.bad(f"needs[{i}]", f"Atom can't look for {x.strip()!r} by itself (it can for {', '.join(KNOWN)}): say how to find it, "
                                 '{"id": "thing", "name": "Thing", "commands": ["thing"]}')
        return Need(x.strip())
    if isinstance(x, list) and x:
        some = tuple(n for y in x if (n := _need(r, y, i)))
        return some or None
    q = r._in(x, f"{r.where('needs')}[{i}]")
    need = Need(q.text("id", like=THING, takes="a word of small letters", need=True), q.words("name"), q.texts("commands"), q.texts("paths"))
    if q.raw and not need.commands and not need.paths:
        q.bad("commands", "is missing: a program (\"commands\") or a place in the home (\"paths\": [\"~/.thing\"]) to know it by")
    q.done()
    return need


def _thing(r, addon):
    kind = r.one_of("kind", list(KINDS))
    if not kind:
        if not r.has("kind"):
            r.bad("kind", f"is missing: one of {', '.join(KINDS)}")
        return None
    k = KINDS[kind]
    if kind == "widget" and re.search(r"-\d+$", r.text("id")):
        r.bad("id", "can't end in a number: that's how a second one on the same screen is called")
    if k.own and not addon.own:
        r.bad("kind", f"a {k.name.lower()} can only be Atom's own, for now")
    tid = r.text("id", addon.id.rpartition(".")[2], like=THING, takes="a word of small letters, digits, - and _")
    t = Thing(addon, kind, tid, r.words("name", addon.name), r.words("line", addon.line), r.text("icon", addon.icon or k.icon), r.words("words"))
    t.more = k.reads(r)
    if not (addon.own and r.flag("built_in")):          # (one that Atom draws itself: the quiet clock, Liquid glass)
        t.file = r.file("file", k.file, need=bool(k.file)) if k.file or r.has("file") else None
    if k.keeps or not r.has("options"):
        t.options = options(r, at=f"{k.keeps}.{t.key}", part=k.part, said=t.name, applies=k.applies, whose=k.whose, given=tuple(k.gives(t))) if k.keeps else ()
    elif kind == "style":
        t.options = options(r)          # (each taskbar keeps its own)
    else:
        r.bad("options", f"a {k.name.lower()} has none of its own: give them to the add-on")
    r.any("options")
    k.after(r, t)
    r.done()
    return t


def parse(raw, folder, own=False, always=False, plain=False):
    """The add-on that `raw`, the object in the addon.json of `folder`, describes. `plain`: one from before there were makers in
    names (old.py). Bad when it can't be used."""
    folder = Path(folder)
    r = Reader(raw, folder, own)
    if r.wrong:
        raise Bad(r.wrong)
    f = r.any("format")
    if f != FORMAT:
        raise Bad([f"format: this Atom reads format {FORMAT}, and this is {f!r}" + (": it needs a newer Atom" if isinstance(f, int) and f > FORMAT else "")])
    aid = r.text("id", like=OWN_ID if own or plain else ID, need=True, takes="a word of small letters, digits, - and _" if own or plain else
                 "who made it and what it's called, in small letters: \"marta.tides\"")
    a = Addon(aid or "x.x", r.words("name", need=True, most=40), folder, own)
    a.line, a.words, a.by, a.page = r.words("line"), r.words("words"), r.text("by", "ViVia Technologies" if own else "", most=80), r.text("page", like=r"https?://\S+", takes="a link")
    a.icon, a.accent = r.text("icon", "extension"), r.text("accent", like=r"#[0-9a-fA-F]{6}", takes="\"#rrggbb\"")
    a.picture = r.file("picture")
    if own:
        a.order = int(r.number("order", 100))
        a.core, a.always, a.settings_page = r.flag("core", always), r.flag("always", always), r.text("settings_page")
        a.desk = r.flag("desk")
        if r.any("packages"):
            a.packages = r.any("packages")
    a.starts = r.flag("on") if r.has("on") else None
    version = r"\d+(\.\d+){0,2}(-[a-z]+\.\d+)?"
    a.version = r.text("version", like=version, takes="numbers: \"1.2\"", need=not own)
    a.atom = r.text("atom", like=version, takes="the Atom you made it with: \"2.0\"", need=not own)
    needs = r.any("needs", [])
    if not isinstance(needs, list):
        r.bad("needs", "should be a list")
        needs = []
    a.needs = tuple(n for i, x in enumerate(needs) if (n := _need(r, x, i)))
    colours = r.any("colours", {})
    if not isinstance(colours, dict) or not all(re.fullmatch(r"#[0-9a-fA-F]{6}", str(c)) for c in colours.values()):
        r.bad("colours", "should be colours by name: {\"tide\": \"#4488cc\"}")
        colours = {}
    a.colours = colours
    a.setup, a.hooks = r.file("setup"), r.some_of("hooks", HOOKS)
    if a.setup and not r.has("hooks"):
        a.hooks = ("enable", "disable")
    a.options = options(r, at=f"modules.{a.id}.config", said=a.name)
    a.things = tuple(t for q in r.each("brings") if (t := _thing(q, a)))
    seen = set()
    for i, t in enumerate(a.things):
        if (t.kind, t.id) in seen:
            r.bad(f"brings[{i}]", f"two of its {KINDS[t.kind].name.lower()}s are called {t.id!r}")
        seen.add((t.kind, t.id))
        if t.kind == "panel" and not t.file and not a.of("bar") and not own:       # (Atom's own: one of its widgets draws it)
            r.bad(f"brings[{i}].file", "is missing: the panel's, or the add-on's widget of the taskbar that draws it")
        if t.kind == "figure" and t["when"] and not any(o.path.endswith("." + t["when"]) for o in a.options):
            r.bad(f"brings[{i}].when", f"there's no option {t['when']!r}")
    if not own and not a.things:
        r.bad("brings", "is missing: what it adds")
    if a.seen or any(o.look for o in a.options):
        a.options = tuple(replace(o, part=DESK) for o in a.options)
    r.done()
    a.notes = tuple(map(shown, r.notes))
    if r.wrong:
        raise Bad(r.wrong)
    return a


def read(folder, own=False, always=False, plain=False):
    """The add-on in `folder`. Bad when it can't be used."""
    f = Path(folder) / FILE
    try:
        raw = json.loads(f.read_text())
    except OSError as e:
        raise Bad([f"{FILE} can't be read: {e.strerror}"]) from None
    except (ValueError, RecursionError) as e:
        raise Bad([f"{FILE} isn't JSON: {e}"]) from None
    return parse(raw, folder, own, always, plain)
