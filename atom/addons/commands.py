"""`atom addon`: what people made for Atom, added, updated, switched and taken away again. Everything a page does with add-ons is one
of these (with --json, or into a pipe, they answer in JSON).

    atom addon                              the ones you added, and what's wrong with any
    atom addon check PATH|LINK              what one is, what it brings and whether it works; nothing changes
    atom addon add PATH|LINK [--yes] [--hash H]     says that, asks, and it's yours (H: only if it's still what was looked at)
    atom addon update [ID] [--yes]          the newest from where it came
    atom addon on|off ID                    off --all: every one of them, from a text console too
    atom addon remove ID                    and everything of it goes
    atom addon link PATH                    a folder you're working on: used where it is, each change of it at the desktop's next start
    atom addon new KIND MAKER.NAME [PATH]   a working example to start from, as your own

PATH: a folder, a .zip or .tar.gz, or a material in one .glsl file."""
import json
import re
import shutil
import sys
from pathlib import Path

from .. import told, util
from ..util import HOME, ROOT
from . import check, fetch, find, get, index, store
from .format import FILE, ID, Bad
from .kinds import KINDS, RUNS
from .reader import shown
from .wear import wearing

EXAMPLES = ROOT / "docs/examples"
# which example a kind starts from, where it isn't one of its own
FROM = {"service": "switch"}


def _stop(e):
    raise SystemExit("\n".join(e.wrong) if isinstance(e, Bad) else str(e))


def _short(p):
    return str(p).replace(str(HOME), "~", 1)


def _size(n):
    return f"{n / (1 << 20):.1f} MB" if n >= 1 << 20 else f"{max(1, round(n / 1024))} KB"


# ---------------------------------------------------------------- what's said of one before it's yours
def about(found, source, was=None):
    """The Found in a person's words."""
    a = found.addon
    brings = {}
    for t in a.things:
        brings.setdefault(KINDS[t.kind].name, []).append(t.name)
    title, line = RUNS[a.runs]
    also = ([f"works in the background ({', '.join(a.units)})"] if a.units else []) + ([f"runs {a.setup.name} when it's switched on and off"] if a.setup else []) \
        + ["draws on the lock screen, beside where your password is typed"] * any("lock" in t["where"] for t in a.of("face"))
    of = lambda x: {(t.kind, t.id): f"{KINDS[t.kind].name.lower()} “{t.name}”" for t in x.things if t.kind != "service"} | {u: f"{u} in the background" for u in x.units} | ({"setup": f"runs {x.setup.name}"} if x.setup else {})
    new = [v for k, v in of(a).items() if k not in of(was)] + ([f"{title.lower()} (before: {RUNS[was.runs][0].lower()})"] if was.runs != a.runs else []) if was else []
    gone = [v for k, v in of(was).items() if k not in of(a)] if was else []
    tried = [f"{found.qml} QML file{'s compile' if found.qml != 1 else ' compiles'}"] * bool(found.qml) + ["its shader builds" + ("" if found.kwin else " (KWin's not tried: that needs glslangValidator)")] * bool(a.of("material")) \
        + ["its QML wasn't tried: that needs Qt's qml"] * (found.qml is None)
    rows = [("Brings", ", ".join(f"{kind} “{'”, “'.join(names)}”" for kind, names in brings.items())), (title, line)] + [("", "It " + ", and ".join(also) + ".")] * bool(also) + [("New", ", ".join(new))] * bool(new) + [("Gone", ", ".join(gone))] * bool(gone) \
        + [("From", _short(source)), ("Checked", ", ".join([f"{found.files} files, {_size(found.bytes)}"] + tried))] + [("Odd", n) for n in found.notes]
    version = f"{was.version} → {a.version}" if was and was.version != a.version else a.version
    return [f"{a.name} {version}" + (f" by {a.by}" if a.by else "") + f"  ({a.id})"] + [a.line] * bool(a.line) + [""] + told.table([["  " + k, v] for k, v in rows])


class No(SystemExit):
    """The person didn't say yes to it."""


def _agree(found, source, was, yes, want):
    """The person says yes to it, now or by --yes."""
    if want and not found.hash.startswith(want):
        raise SystemExit("it isn't what was looked at any more: look at it again (atom addon check)")
    if yes:
        return
    if told.AS_JSON or not sys.stdin.isatty():
        raise SystemExit("this asks first: say --yes (atom addon check says what it is)")
    print("\n".join(about(found, source, was)) + "\n")
    if input(("Update it" if was else "Add it") + "? [y/N] ").strip().lower() not in ("y", "yes"):
        raise No("nothing was changed")


# ---------------------------------------------------------------- adding
def _put_on(a, was=None):
    """What an add-on brings, where the desktop finds it. What didn't work, in words."""
    from .. import material_kit, modules
    from ..options import effects
    failed = []
    for t in a.of("material"):
        try:
            material_kit.build(t)
        except material_kit.MaterialError as e:
            failed.append(f"{t.name}: {e}")
    if modules.is_enabled(a):       # (what it no longer has; one that's off has nothing there: follow())
        modules.put_away(a.id, keep=modules.links(a))
    if was and a.units:             # (`enable --now` leaves a unit that runs as it is)
        util.run("systemctl", "--user", "daemon-reload", quiet=True, timeout=15)
        util.run("systemctl", "--user", "try-restart", *a.units, quiet=True, timeout=30)
    try:
        modules.follow(a)
    except modules.Incomplete as e:
        failed += e.failed
    if modules.is_enabled(a):
        if a.colours:               # (they go in the palettes)
            failed += effects.run([], themed=True)
    index.write()
    return failed


def _abs(source):
    return source if "://" in str(source) else str(Path(source).expanduser().resolve())


def _held(source, was=None, yes=False, want="", linked=False, came_from=None):
    """Looks at what's at `source`, asks, and it's added. (The add-on, the Found, what didn't work.)"""
    with fetch.get(source) as (d, before):
        found = check.look(d, before or bool(was) and "." not in was.id)
        if was and found.addon.id != was.id:
            raise SystemExit(f"it's {found.addon.id} there now, not {was.id}")
        was = was or get(found.addon.id)
        e = store.entries().get(found.addon.id, {})
        if was and not was.held and e.get("hash") == found.hash and bool(e.get("linked")) == linked:
            return was, found, None
        _agree(found, source, was, yes, want)
        util.hold_lock()
        a = store.keep(found.addon, _the_folder(source) if linked else d, came_from or _abs(source), linked)
    return a, found, _put_on(a, was)


def _the_folder(source):
    return fetch._root(Path(source).expanduser().resolve())


def _said(a, found, failed, did):
    """(What came of it as JSON, in words.) `failed` None: nothing was done."""
    from .. import modules
    on_ = modules.is_enabled(a)
    words = [f"{a.name} {did}."] + ([f"  {x}" for x in _where(a)] if on_ else [f"  It's off until you switch it on: atom addon on {a.id}"])
    return check.said(found) | {"on": on_, "failed": failed or [], "changed": failed is not None}, words if failed is not None else [f"{a.name} {a.version} is the newest there."]


def _answer(a, found, failed, did):
    said, words = _said(a, found, failed, did)
    told.answer(said, lambda _: words)
    if failed:
        raise SystemExit(f"{a.name} {did}, but " + "; ".join(failed))


HOW = {"material": "atom material {key}", "face": "atom desk clock {key} (or atom lockscreen {key})", "ring": "atom selector {key}", "style": "atom bar style {key}",
       "bar": "it's among what the taskbar can hold (atom customize taskbar)", "button": "it's among what the taskbar can hold (atom customize taskbar)", "switch": "it's in the Control Center",
       "widget": "atom desk add {key}", "panel": "atom open {key}   (a key for it: atom keys set {key} 'Meta+Shift+P')"}


def _where(a):
    """How to wear what it brings."""
    return list(dict.fromkeys(f"{t.name}: {how.format(key=t.key)}" for t in a.things if (how := HOW.get(t.kind))))


def add(source, yes=False, want=""):
    a, found, failed = _held(source, yes=yes, want=want)
    _answer(a, found, failed, "is yours now")


def link(source):
    if not Path(source).expanduser().is_dir():
        raise Bad([f"it takes a folder with an {FILE}, and {_short(source)} isn't one"])
    a, found, failed = _held(source, yes=True, linked=True)
    if a.of("face"):
        check._face_parts(store.read(store.folder(a.id), plain="." not in a.id))
    _answer(a, found, failed, "is used from " + _short(store.folder(a.id)))


def _newest(a, yes):
    e = store.entries()[a.id]
    if e.get("linked"):
        raise SystemExit(f"{a.name} is used from {_short(e['linked'])}: it's always as it is there")
    if not e.get("from"):
        raise Bad(["nothing says where it came from: add it again"])
    return _held(str(e["from"]), was=a, yes=yes)


def update(word="", yes=False):
    if word:
        now, found, failed = _newest(_mine(word), yes)
        return _answer(now, found, failed, f"is {now.version} now")
    out, words, wrong = [], [], []
    for a in [a for a in store.added() if not store.entries()[a.id].get("linked")]:         # (each by itself: a no is for that one)
        try:
            now, found, failed = _newest(a, yes)
        except No:
            words.append(f"{a.name} {a.version} stays.")
        except (Bad, SystemExit) as e:
            wrong.append(f"{a.name}: {e}")
        else:
            said, lines = _said(now, found, failed, f"is {now.version} now")
            out.append(said)
            words += lines
            wrong += [f"{a.name}: {x}" for x in failed or []]
    told.answer({"updated": out, "failed": wrong}, lambda _: words or ["You added none yet."] * (not wrong))
    if wrong:
        raise SystemExit("\n".join(wrong))


# ---------------------------------------------------------------- on, off, gone
def _mine(word):
    a = find(word)
    if a and not a.own:
        return a
    if word in store.entries():
        raise SystemExit(f"{shown(word)} can't be read: atom addon remove {shown(word)} takes it away")
    raise SystemExit(f"{a.name} is Atom's own: atom modules" if a else f"you have no add-on {word!r}" + (": " + ", ".join(x.id for x in store.added()) if store.added() else ""))


def on(word, yes=False):
    """Switched on. One that was held asks again: it's looked at as it is now."""
    from .. import modules
    a = _mine(word)
    if a.held:
        e = store.entries()[a.id]
        a, found, failed = _held(str(store.folder(a.id)), was=a, yes=yes, linked=bool(e.get("linked")), came_from=e.get("from"))
        if modules.is_enabled(a):
            return _answer(a, found, failed, "is on again")
    modules.switch(a, "on")


def off(word):
    from .. import modules
    modules.switch(_mine(word), "off")


def all_off():
    """What a text console has when the desktop doesn't start."""
    from .. import modules
    some = [a for a in store.added() if modules.is_enabled(a)]
    for a in some:
        modules.set_mode(a, "off", apply_live=False)
        try:
            modules.follow(a)
        except modules.Incomplete as e:
            print(f"{a.name}: {e}", file=sys.stderr)
    for aid in store.unread():
        modules.put_away(aid)
    index.write()
    told.answer({"off": [a.id for a in some]}, lambda _: [", ".join(a.name for a in some) + (" is off." if len(some) == 1 else " are off.") if some else "None was on."])


def hold(ids, why):
    """Those aren't used from now on, and nothing of them is left running or linked (guard.py; verify()). Their names."""
    from .. import modules
    for aid in ids:
        store.note(aid, held=why)
    now, out = {a.id: a for a in store.added()}, []
    for aid in ids:
        out.append(now[aid].name if aid in now else shown(aid))
        try:
            if aid in now:
                modules.follow(now[aid])
            elif failed := modules.put_away(aid)[1]:
                raise modules.Incomplete(False, failed)
        except modules.Incomplete as e:
            util.warn("addons: %s: %s", aid, e)
    index.write()
    return out


def verify():
    """Holds the ones whose files aren't what was agreed to, and says so; nothing is left running of those that can't be read. The
    ids of the first."""
    from .. import modules
    for aid in store.unread():
        modules.put_away(aid)
    ids = store.changed()
    for aid, name in zip(ids, hold(ids, "changed") if ids else []):
        util.notify(f"{name} is off", f"Its files changed since you added it. atom addon on {aid} shows what's there and asks again.", "dialog-warning", f"addon-{aid}")
    return ids


def remove(word):
    """Everything of it goes: what wears it goes back to what it wore without, its widgets leave the taskbar, its units and links and
    settings go, then its files."""
    from .. import bar, buttons, desk, modules, options
    did, failed, aid = [], [], word if word in store.entries() else _mine(word).id
    a = next((x for x in store.added() if x.id == aid), None)
    util.hold_lock()
    if a:
        words, wears = (f"{a.name}", f"{a.name} is gone"), wearing(a)
        if wears.pop("desk.widgets", None):
            desk.change(desk.without([t.key for t in a.of("widget")], keys=True), words)
            did.append("the desktop is without it")
        for path, at in wears.items():
            for s in at:
                options.change({path: None}, None if s is None else [s], words, keep=True)
            did.append(f"{options.find(path).said} is as it was without it")
        styles, widgets = {t.key for t in a.of("style")}, [t["widget"] for t in a.of("bar")] + [f"{buttons.WIDGET}#{t.key}" for t in a.of("button")]
        try:
            if worn := [b["id"] for b in bar.bars() if b["kind"] == "atom" and b.get("style") in styles] if styles else []:
                bar.set_style(worn, "islands", {})
                did.append("the taskbar has Atom's own style")
            if widgets and bar.drop(widgets):
                did.append("its widgets are off the taskbar")
        except Exception as e:      # (no desktop runs: a taskbar shows nothing where a widget isn't there any more)
            util.warn("addons: %s on the taskbar: %s", aid, e)
        for name in ("disable", "uninstall") if a.held != "changed" else ():
            r, _ = modules.hook(a, name)
            failed += [f"its {name} hook failed: {modules.why(r)}"] if r and r.returncode else []
    gone, still = modules.put_away(aid)
    failed += still
    if gone:
        did.append(f"{', '.join(gone)} {'is' if len(gone) == 1 else 'are'} gone from where the desktop finds {'it' if len(gone) == 1 else 'them'}")
    _forget(a, aid)
    store.drop(aid)
    index.write()
    name = a.name if a else aid
    told.answer({"id": aid, "removed": True, "did": did, "failed": failed}, lambda _: [f"{name} is gone."] + [f"  {x}" for x in did])
    if failed:
        raise SystemExit(f"{name} is gone, but " + "; ".join(failed))


def _forget(a, aid):
    """What the settings say of it."""
    from .. import desk
    from ..options import stores
    with util.edit_settings() as cfg:
        stores.write(cfg, ["modules", *aid.split(".")], None)
        for t in a.things if a else ():
            if t.kind == "widget":
                desk.forget(cfg, t.key)
            elif t.keeps:
                stores.write(cfg, [KINDS[t.kind].keeps, *t.key.split(".")], None)


# ---------------------------------------------------------------- making one
def new(kind, aid, to=""):
    if kind not in KINDS or KINDS[kind].own:
        raise SystemExit("a kind is one of " + ", ".join(k for k, x in KINDS.items() if not x.own))
    if not re.fullmatch(ID, aid):
        raise SystemExit("it's called by who makes it and what it is, in small letters: marta.tides")
    maker, _, name = aid.partition(".")
    d = Path(to or name).expanduser()
    if d.exists() and (not d.is_dir() or any(d.iterdir())):
        raise SystemExit(f"{_short(d)} is there already")
    src = EXAMPLES / FROM.get(kind, kind)
    raw, title = json.loads((src / FILE).read_text()), name.replace("-", " ").capitalize()
    its = re.compile(r"\b" + re.escape(raw["id"]).replace(r"\.", "([.-])") + r"\b")            # (you.awake, com.you.awake, you-awake.service)
    module = lambda who, what: (who + "-" + what).title().replace("-", "")          # (its QML module: YouFocus)
    quoted = {f'"{raw["name"]}"': f'"{title}"', f'"{raw["by"]}"': f'"{maker.replace("-", " ").title()}"'}

    def called(text):
        text = its.sub(lambda m: maker + m[1] + name, text).replace(module(*raw["id"].split(".")), module(maker, name))
        for was, now in quoted.items():
            text = text.replace(was, now)
        return text
    for f in store.files(src):
        at = d / called(str(f.relative_to(src)))
        at.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(f, at)
        at.write_text(called(f.read_text()))
    told.answer({"id": aid, "at": str(d)}, lambda _: [f"{title} is in {_short(d.resolve())}: a working {KINDS[kind].name.lower()}.", f"See it on your desktop: atom addon link {_short(d)}",
                                                     "What its addon.json can say, and what it's handed: docs/ADDONS.md"])


# ---------------------------------------------------------------- before there was one format
OLD = ("modules", "materials", "bar-styles", "selectors", "lock-faces")


def bring_over():
    """The folders of before (~/.config/atom-plasma/materials/<name> ...) as add-ons, once: they were yours already, so nothing is
    asked. A module only comes switched on if it was. They stay where they were. (What was brought, what couldn't be.)"""
    from .. import modules, options
    done, failed = [], []
    if why := util.unreadable(store.REGISTRY, dict):
        return done, [f"{_short(store.REGISTRY)} can't be read: {why}"]
    seen = set((util.load_json(store.REGISTRY) or {}).get("before") or [])
    for d in [d for top in OLD for d in sorted((util.CONFIG / top).glob("*/")) if f"{top}/{d.name}" not in seen]:
        try:
            with fetch.get(d) as (at, before):
                found = check.look(at, before)
                if other := get(found.addon.id):
                    raise Bad([f"{other.name} ({other.id}) is called so already: give this one an \"id\" of its own"])
                a = store.keep(found.addon, at, d)
            if d.parent.name == "modules" and options.get(f"modules.{a.id}.mode") != "on":
                options.put({f"modules.{a.id}.mode": "off"})
            failed += [f"{a.name}: {x}" for x in _put_on(a)]
            done.append(a.name + ("" if modules.is_enabled(a) else f" (off until you switch it on: atom addon on {a.id})"))
        except Bad as e:
            failed.append(f"{_short(d)}: {'; '.join(e.wrong)} (put it right, then: atom addon add {_short(d)})")
        except Exception as e:      # (whatever is odd about one folder, an update of Atom goes on)
            util.warn("addons: %s didn't come over: %s: %s", d, type(e).__name__, e)
            failed.append(f"{_short(d)}: {type(e).__name__}: {shown(e)}")
        seen.add(f"{d.parent.name}/{d.name}")
        with util.locked("addons"):
            reg = util.load_json(store.REGISTRY) or {"format": store.FORMAT, "addons": {}}
            util.save_choices(store.REGISTRY, reg | {"before": sorted(seen)})
    return done, failed


# ---------------------------------------------------------------- the command
def _list():
    from .. import modules
    verify()
    rows = []
    for a in store.added():
        e = store.entries()[a.id]
        state = "held: " + store.HELD.get(a.held, a.held) if a.held else "on" if modules.is_enabled(a) else "off"
        rows.append({"id": a.id, "name": a.name, "version": a.version, "by": a.by, "on": modules.is_enabled(a), "held": a.held, "state": state, "runs": a.runs,
                     "from": e.get("from", ""), "linked": e.get("linked", ""), "brings": [[KINDS[t.kind].name, t.name] for t in a.things]})
    wrong = [what for what, _ in store.problems()]

    def words(_):
        if not rows and not wrong:
            return ["You added none yet. A folder, a .zip or a link: atom addon add PATH", "Make one: atom addon new " + "|".join(k for k, x in KINDS.items() if not x.own) + " MAKER.NAME"]
        return told.table([[("* " if r["on"] else "  ") + r["id"], f"{r['name']} {r['version']}", r["state"], ", ".join(dict.fromkeys(k for k, _ in r["brings"])),
                            "from " + _short(r["linked"]) if r["linked"] else ""] for r in rows]) + [""] * bool(wrong) + wrong
    told.answer({"addons": rows, "wrong": wrong}, words)


def main(args):
    flags, want = {f: f in args for f in ("--yes", "--all")}, ""
    args = [x for x in args if x not in flags]
    if "--hash" in args:
        i = args.index("--hash")
        want = args[i + 1].lower() if i + 1 < len(args) else ""
        if not re.fullmatch(r"[0-9a-f]{12,64}", want):          # (a script whose variable was empty isn't let through)
            raise SystemExit("--hash takes the hash atom addon check gave, 12 letters of it at least")
        del args[i:i + 2]
    sub, rest = (args[0] if args else "list"), args[1:]
    try:
        if sub == "list" and not rest:
            _list()
        elif sub == "check" and len(rest) == 1:
            with fetch.get(rest[0]) as (d, before):
                found = check.look(d, before)
                told.answer(check.said(found) | {"source": rest[0], "says": RUNS[found.addon.runs]}, lambda _: about(found, rest[0], get(found.addon.id)))
        elif sub == "add" and len(rest) == 1:
            add(rest[0], flags["--yes"], want)
        elif sub == "link" and len(rest) == 1:
            link(rest[0])
        elif sub == "update" and len(rest) < 2:
            update(*rest, yes=flags["--yes"])
        elif sub == "remove" and len(rest) == 1:
            remove(rest[0])
        elif sub == "on" and len(rest) == 1:
            on(rest[0], flags["--yes"])
        elif sub == "off" and flags["--all"]:
            all_off()
        elif sub == "off" and len(rest) == 1:
            off(rest[0])
        elif sub == "hold" and not rest:            # (displayd's: guard.py)
            from . import guard
            guard.hold()
        elif sub == "new" and len(rest) in (2, 3):
            new(*rest)
        else:
            raise SystemExit(__doc__.split("\n\n")[1])
    except Bad as e:
        _stop(e)
