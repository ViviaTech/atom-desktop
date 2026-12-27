"""Atom's keys: the ones that work anywhere, by what they're for (Atom Settings' page "Atom's keys", `atom keys`).

KDE's shortcut service (kglobalaccel, in KWin) has every one of them and is asked each time, nothing is kept here: a key
changed on KDE's Shortcuts page is changed on Atom's too. A key somebody else has is only taken when that was agreed to.
A key is Qt's number of it everywhere here (`code`): the modifiers' bits and the key's own.
"""
import json
import sys
from pathlib import Path

from . import addons, changes, modules, util

APPS = Path.home() / ".local/share/applications"
RC = Path.home() / ".config/kglobalshortcutsrc"
SHIFT, CTRL, ALT, META = MODS = 0x02000000, 0x04000000, 0x08000000, 0x10000000
KEY = 0x01ffffff
META_ALONE = 0x01000022
WORDS = {"Esc": 0x01000000, "Tab": 0x01000001, "Backspace": 0x01000003, "Return": 0x01000004, "Enter": 0x01000005, "Ins": 0x01000006,
         "Del": 0x01000007, "Pause": 0x01000008, "Print": 0x01000009, "Home": 0x01000010, "End": 0x01000011, "Left": 0x01000012,
         "Up": 0x01000013, "Right": 0x01000014, "Down": 0x01000015, "PgUp": 0x01000016, "PgDown": 0x01000017, "Menu": 0x01000055,
         "Volume Down": 0x01000070, "Volume Mute": 0x01000071, "Volume Up": 0x01000072, "Media Play": 0x01000080,
         "Media Stop": 0x01000081, "Media Previous": 0x01000082, "Media Next": 0x01000083, "Home Page": 0x01000090,
         "Search": 0x01000092, "Tools": 0x010000f1, "Space": 0x20, "Meta": META_ALONE, **{f"F{i}": 0x0100002f + i for i in range(1, 36)}}
LAUNCH = "_launch"          # (what KDE calls the one action of an application)
SHELL = "atom_desktop"      # the shell's own, which are its panels' (qml/Atom/Hotkeys.qml registers them)
CLIPBOARD = ("plasmashell", "show-on-mouse-pos")        # KDE's clipboard list
SWITCHER = ("kwin", "Walk Through Windows")
BACK = {SWITCHER: ("kwin", "Walk Through Windows (Reverse)")}       # what goes the other way with Shift held: it follows its key


def text(code):
    """'Meta+Shift+W', '' for none."""
    if not code:
        return ""
    k = code & KEY
    name = next((w for w, c in WORDS.items() if c == k), chr(k) if 0x20 < k < 0x01000000 else f"key {k:#x}")
    return "+".join([w for w, m in (("Meta", META), ("Ctrl", CTRL), ("Alt", ALT), ("Shift", SHIFT)) if code & m] + [name])


def code_of(words):
    """The number of 'Meta+Shift+W' (or of a number as text), None for what isn't a key."""
    words = str(words).strip()
    if words.isdigit():
        return int(words)
    head, _, last = (words[:-2], "", "+") if words.endswith("++") else words.rpartition("+")
    mods = {"meta": META, "super": META, "win": META, "ctrl": CTRL, "alt": ALT, "shift": SHIFT}
    code = 0
    for m in [x for x in head.split("+") if x]:
        if m.strip().lower() not in mods:
            return None
        code |= mods[m.strip().lower()]
    last = last.strip()
    key = next((c for w, c in WORDS.items() if w.lower() == last.lower()), ord(last.upper()) if len(last) == 1 else None)
    return None if key is None else code | key


def usable(code):
    """Why a key can't be one of these ('' when it can): alone, a letter, an arrow or Shift would be taken from every app."""
    k = code & KEY
    if k == META_ALONE and not code & ~KEY:
        return ""
    if 0x01000020 <= k <= 0x01000026:           # Shift, Ctrl, Meta, Alt, the locks
        return "Press a key together with Meta, Ctrl or Alt."
    alone = 0x01000030 <= k <= 0x01000052 or 0x01000061 <= k < 0x01001100 or k in (WORDS["Print"], WORDS["Pause"])      # F1..., the media keys
    return "" if alone or code & (META | CTRL | ALT) else "Hold Meta, Ctrl or Alt with it: alone, no app would get this key any more."


class Service:
    """KDE's shortcuts over D-Bus. An action goes by (component, action)."""

    def __init__(self):
        import dbus
        self.dbus, self.bus = dbus, dbus.SessionBus()
        self.accel = dbus.Interface(self.bus.get_object("org.kde.kglobalaccel", "/kglobalaccel", introspect=False),
                                    "org.kde.KGlobalAccel")

    def _id(self, who, name=""):
        return self.dbus.Array([who[0], who[1], name or who[0], name or who[1]], signature="s")

    def known(self, who):
        try:
            return bool(self.accel.getComponent(who[0]))
        except self.dbus.DBusException:         # (no such component)
            return False

    def codes(self, who):
        return [int(c) for c in self.accel.shortcut(self._id(who)) if int(c)]

    def at_first(self, who):
        """The keys it comes with."""
        return [int(c) for c in self.accel.defaultShortcut(self._id(who)) if int(c)]

    def set(self, who, codes):
        self.accel.setForeignShortcut(self._id(who), self.dbus.Array(codes, signature="i"))

    def holders(self, code):
        """[(who, what it does, whose)] of a key."""
        return [((str(h[2]), str(h[0])), str(h[1]), str(h[3])) for h in self.accel.getGlobalShortcutsByKey(self.dbus.Int32(code))]

    def register(self, who, name):
        self.accel.doRegister(self._id(who, name))

    def run(self, who):
        path = self.accel.getComponent(who[0])
        self.dbus.Interface(self.bus.get_object("org.kde.kglobalaccel", path, introspect=False),
                            "org.kde.kglobalaccel.Component").invokeShortcut(who[1])


def _app(i):
    return f"{i}.desktop", LAUNCH


def _tool(feature):
    from . import caps
    return lambda cfg: caps.feature(feature, cfg)


def panels(cfg=None):
    """The panels a key can open: [(their add-on, the panel)], Atom's own first."""
    return [(a, t) for a in sorted(addons.every(), key=lambda a: (not a.always, not a.own, a.order)) if a.always or modules.is_enabled(a, cfg)
            for t in a.of("panel") if not t["inner"]]


def _action(t):
    return SHELL, t["action"] or t.key


def _panel_rows(cfg, always):
    return {t.key: ("Everywhere" if always else "Modules", t.name, _action(t), [t["keys"]] if t["keys"] else [], None)
            for a, t in panels(cfg) if a.always == always}


# id: (group, name, whose, its own keys, when it's there)
def _own(cfg):
    from .install import LAUNCHERS

    def launcher(i):
        return _app(i), [LAUNCHERS[i][3]]
    return {
        "launcher": ("Everywhere", "Launcher and search", ("plasmashell", "activate application launcher"), ["Meta", "Alt+F1"], None),
        "search": ("Everywhere", "Search on its own", _app("org.kde.krunner"), ["Alt+Space", "Alt+F2", "Search"], None),
        **_panel_rows(cfg, True),
        "settings": ("Everywhere", "Settings", _app("systemsettings"), ["Meta+I", "Tools"], None),
        "power": ("Everywhere", "Power", ("ksmserver", "Log Out"), ["Ctrl+Alt+Del"], None),
        "theme": ("The look", "Customize, at the wallpaper", *launcher("net.local.rice-wallpapers"), None),
        "next": ("The look", "Next wallpaper", *launcher("net.local.rice-wall-next"), None),
        "previous": ("The look", "Previous wallpaper", *launcher("net.local.rice-wall-prev"), None),
        "random": ("The look", "A random wallpaper", *launcher("net.local.rice-wall-random"), None),
        "switcher": ("Windows and games", "Window switcher", SWITCHER, ["Alt+Tab", "Meta+Tab"], None),
        "tiling": ("Windows and games", "Arrange windows automatically", *launcher("net.local.rice-tiling"), _tool("tiling")),
        "games": ("Windows and games", "Game menu", *launcher("net.local.rice-gamemenu"), _tool("gamekeeper")),
        **_panel_rows(cfg, False),
    }


def _desktop(i):
    """An application file of Atom's: {Name, ...}, None when it isn't there or isn't Atom's."""
    try:
        body = (APPS / i).read_text()
    except (OSError, UnicodeDecodeError):
        return None
    got = dict(line.split("=", 1) for line in body.splitlines() if "=" in line and not line.startswith("#"))
    return got if got.get("X-AtomPlasma") == "true" else None


def _rows(cfg=None):
    """[{id, group, name, who, own (its own keys)}] of the keys this desktop has."""
    cfg = util.settings() if cfg is None else cfg
    mine = _own(cfg)
    out = [{"id": i, "group": group, "name": name, "who": who, "own": [code_of(k) for k in own]}
           for i, (group, name, who, own, there) in mine.items() if not there or there(cfg)]
    taken = {who[0] for _, _, who, *_ in mine.values()}         # (those that are off too: they aren't a module's)
    # what a module put among the applications, with a key of its own
    for f in sorted(APPS.glob("*.desktop")) if APPS.is_dir() else []:
        d = None if f.name in taken else _desktop(f.name)
        rc = _wanted(f.name) if d else ""
        if rc:
            out.append({"id": f.stem, "group": "Modules", "name": d.get("Name", f.stem), "who": (f.name, LAUNCH), "own": []})
    return out


def _wanted(component):
    """The keys KDE's file has for an application, as it writes them ('' when it has none, or no line)."""
    from . import kde
    keys = kde.kde_read(RC).get(("services", component), {}).get(LAUNCH) or ""
    return "" if keys.split(",")[0].strip().lower() == "none" else keys


def _learn(service, who, name):
    """KDE's service is told of an application it doesn't know yet. Whether it knows it now."""
    if not service.known(who):
        util.run("kbuildsycoca6", quiet=True)           # (it finds an application in KDE's list of them)
        service.register(who, name)
    return service.known(who)


def wake(service=None):
    """The keys of Atom's applications (wallpapers, tiling, the game menu, a module's) work at once: KDE's service reads
    new ones when the session starts, or when it's told of them. Only a key nobody has. The ones given: [component]."""
    service = service or Service()
    given = []
    for f in sorted(APPS.glob("*.desktop")) if APPS.is_dir() else []:
        d, want = _desktop(f.name), ""
        if d:
            want = _wanted(f.name)
        if not want or service.known((f.name, LAUNCH)):
            continue
        if not _learn(service, (f.name, LAUNCH), d.get("Name", f.stem)):
            continue                                    # (then at the next login)
        codes = [code_of(k) for k in want.split(",")[0].replace("\\t", "\t").split("\t")]
        service.set((f.name, LAUNCH), [c for c in codes if c and not service.holders(c)])
        given.append(f.name)
    return given


def give_first(service=None, cfg=None):
    """On a first run: a panel with a key of its own gets it, if it's free; the clipboard's also from KDE's clipboard list, while that
    has it by default (the same history, drawn by Atom). Any other time the shell gives a new panel's key itself (qml/Atom/Hotkeys.qml).
    Returns the keys given, in words."""
    service, given = service or Service(), []
    for _, t in panels(cfg):
        who, code = _action(t), code_of(t["keys"]) if t["keys"] else 0
        if not code or service.codes(who):
            continue
        have = [w for w, *_ in service.holders(code)]
        if t.key == "clipboard" and have == [CLIPBOARD] and service.codes(CLIPBOARD) == service.at_first(CLIPBOARD):
            label = "Show Clipboard Items at Mouse Position"
            changes.keys(RC, {CLIPBOARD[:1]: {CLIPBOARD[1]: (f"Meta+V,Meta+V,{label}", f"none,Meta+V,{label}")}})
            service.set(CLIPBOARD, [])
            have = []
        if have:
            util.log("%s stays with %s %s", t["keys"], *have[0])
            continue
        service.register(who, t.name)
        service.set(who, [code])
        given.append(t["keys"])
    return given


def _codes(service, row):
    """Its keys, the one that counts first (KDE keeps them in no order): what was picked, then its own as they're listed."""
    codes = service.codes(row["who"])
    return [c for c in codes if c not in row["own"]] + [c for c in row["own"] if c in codes]


def _whose(rows, holder):
    """Who has a key, in words: one of Atom's by its name here, 'Overview (KWin)', or the application."""
    who, does, whose = holder
    mine = next((r["name"] for r in rows if tuple(r["who"]) == who), None)
    if mine:
        return mine
    return whose if who[1] == LAUNCH or not does else f"{does} ({whose})" if whose and whose != does else does


def listed(service=None, cfg=None):
    """[{id, group, name, codes, text, own, changed, waits}]: `changed` when it isn't its own key any more, `waits` when KDE
    only gives it at the next login."""
    service = service or Service()
    out = []
    for r in _rows(cfg):
        codes = _codes(service, r)
        waits = r["who"][0].endswith(".desktop") and not service.known(r["who"])
        if waits:
            codes = [c for c in map(code_of, _wanted(r["who"][0]).split(",")[0].replace("\\t", "\t").split("\t")) if c]
        out.append({"id": r["id"], "group": r["group"], "name": r["name"], "codes": codes, "text": [text(c) for c in codes],
                    "own": r["own"], "changed": bool(r["own"]) and codes != r["own"], "waits": waits})
    return out


def _find(rows, i):
    row = next((r for r in rows if r["id"] == i), None)
    if row is None:
        sys.exit(f"no key goes by '{i}' (atom keys lists them)")
    return row


def _set(service, who, codes):
    service.set(who, codes)
    if back := BACK.get(tuple(who)):
        service.set(back, [c | SHIFT for c in codes if not c & SHIFT and not [h for h in service.holders(c | SHIFT) if h[0] != back]])


def give(i, code, take=False, service=None, cfg=None):
    """Make `code` the key of `i` (0: none): {ok} or {ok: False, why} or {ok: False, holders: [who has it]}. `take`: from them.
    A second key it had (Alt+F1 for the launcher) stays."""
    service = service or Service()
    rows = _rows(cfg)
    row = _find(rows, i)
    if not code:
        _set(service, row["who"], [])
        return {"ok": True}
    why = usable(code)
    if why:
        return {"ok": False, "why": why}
    if row["who"][0].endswith(".desktop") and not _learn(service, row["who"], row["name"]):
        return {"ok": False, "why": "KDE doesn't know it yet: it can have a key after you log in again."}
    others = [h for h in service.holders(code) if h[0] != tuple(row["who"])]
    if others and not take:
        return {"ok": False, "holders": [_whose(rows, h) for h in others]}
    for who, *_ in others:
        service.set(who, [c for c in service.codes(who) if c != code])
    _set(service, row["who"], [code] + [c for c in _codes(service, row)[1:] if c != code])
    return {"ok": True}


def reset(i=None, service=None, cfg=None):
    """Its own keys again (every one's, without `i`), except one somebody else has by now: {ok, kept: [(name, key, who has it)]}."""
    service = service or Service()
    rows = _rows(cfg)
    todo = [r for r in ([_find(rows, i)] if i else rows) if r["own"] and _codes(service, r) != r["own"]]
    kept, free = [], {}
    if not i:                       # (two that swapped keys: both let go first)
        for r in todo:
            _set(service, r["who"], [])
    for r in todo:
        free[r["id"]] = []
        for c in r["own"]:
            others = [h for h in service.holders(c) if h[0] != tuple(r["who"])]
            if others:
                kept.append((r["name"], text(c), _whose(rows, others[0])))
            else:
                free[r["id"]].append(c)
        _set(service, r["who"], free[r["id"]])
    return {"ok": not kept, "kept": kept}


def run(i, service=None, cfg=None):
    """Do what the key does, now."""
    service = service or Service()
    row = _find(_rows(cfg), i)
    if row["who"][0].endswith(".desktop"):
        _learn(service, row["who"], row["name"])
    service.run(row["who"])


USAGE = "atom keys [--json] | set KEY 'Meta+G' [--take] | clear KEY | reset KEY | reset --all | run KEY"


def cli(args):
    as_json, args = "--json" in args, [a for a in args if a != "--json"]
    take, args = "--take" in args, [a for a in args if a != "--take"]
    sub = args[0] if args else "list"
    if sub == "list" and len(args) < 2:
        got = listed()
        if as_json:
            print(json.dumps(got))
            return 0
        group = None
        for r in got:
            if r["group"] != group:
                group = r["group"]
                print(("\n" if r is not got[0] else "") + group)
            print(f"  {r['id']:<14} {r['name']:<32} {'  or  '.join(r['text']) or '-'}" + ("   (after you log in again)" if r["waits"] else ""))
        return 0
    if sub == "set" and len(args) == 3:
        code = code_of(args[2])
        got = {"ok": False, "why": f"'{args[2]}' isn't a key (like Meta+G)"} if not code else give(args[1], code, take)
    elif sub == "clear" and len(args) == 2:
        got = give(args[1], 0)
    elif sub == "reset" and len(args) == 2:
        got = reset(None if args[1] == "--all" else args[1])
    elif sub == "run" and len(args) == 2:
        run(args[1])
        got = {"ok": True}
    else:
        sys.exit(USAGE)
    if as_json:
        print(json.dumps(got))
        return 0
    if got.get("holders"):
        print(f"{text(code)} is in use: {', '.join(got['holders'])}. Add --take to use it here instead.")
    for name, key, whose in got.get("kept", []):
        print(f"{name}: {key} is in use now ({whose})")
    if got.get("why"):
        print(got["why"])
    return 0 if got["ok"] else 1
