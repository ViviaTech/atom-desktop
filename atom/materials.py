"""Surface materials: what each screen's taskbar, launcher (and power page), panels, windows and on-screen keyboard
are made of. Panels are the taskbar's sheets (the Control Center, the calendar, an app's menu); windows are apps,
notifications, the game menu and Atom Settings.

Seven built in, in three kinds, and the ones people add (`rice.py material add`, ~/.config/atom-plasma/materials):
  opaque     solid (Solid), satin (Satin), aurora (Aurora): nothing behind shows through
  wallpaper  matte (Sanded glass: the wallpaper blurred), none (Clear: the wallpaper itself): the wallpaper
             shows, never the windows behind
  live       clear (Blur: KWin's live blur of whatever is behind), liquid (Liquid glass): windows behind show
Each is a field as big as the screen, and every surface shows its own cut of it, so one material looks the same on
every surface of a screen. All but Liquid glass are plugins: one GLSL function in Atom's frame, with a manifest
(qml/Atom/materials/README.md; atom/material_kit.py reads, checks and builds them).

Each screen (display id) keeps five plain values, one per part (settings materials.<display id> = {taskbar,
launcher, sheets, windows, keyboard}). Nothing links or overrides them. The Theme page's "All screens" and its
place picker only choose what one pick writes. A screen with no entry wears the main screen's, so a new screen
mirrors the main one. With no entries at all, the old settings apply: bar.style, backdrop.style, and Blur for the
windows. The first pick writes an entry for every screen plugged in, so a later pick never changes a screen it
wasn't made on. (An entry from before the panels and the keyboard had their own: they wear its taskbar's and its
windows', as they did then.)

Every palette carries its screen's (`_materials`) for the shell (Prefs.material(), Atom Material). The windows' part
also goes to KWin (WINDOWS, window-materials.json): pkg/atom-glass draws it under each app window on that screen.

What can be adjusted: a material's own parameters (settings material_params.<id>), the same wherever it's worn; and
per place (AREAS), on every screen or on one, its colour, how much of it, the frost of Liquid glass, and whether text
is kept readable there (settings material_places.<area>, and material_places.<display id>.<area> over it).

A mix is a material with those choices under a name (settings material_mixes.<id> = {name, material, adds}), to wear on
any place. Wearing one writes the same plain values as picking them one by one: changing or deleting it later changes
nothing that wears it.
"""
import contextlib
import json
import os
import re

from . import kde, material_kit, palette, tokens, util
from .util import STATE

# Atom's own: id -> (Theme page name, kind, the window contract's mode for effects built before materials were
# plugins: 0..4 the field materials they had; None: not a field). The field ones are plugins in
# qml/Atom/materials/ (their manifests hold the rest); Liquid glass is LiquidGlass.
MATERIALS = {
    "solid": ("Solid", "opaque", 0),
    "satin": ("Satin", "opaque", 1),
    "aurora": ("Aurora", "opaque", 2),
    "matte": ("Sanded glass", "live", 3),
    "clear": ("Blur", "live", 5),
    "liquid": ("Liquid glass", "live", None),
    "none": ("Clear", "transparent", 4),
}
PARTS = ("taskbar", "launcher", "sheets", "windows", "keyboard")
FOLLOWS = {"sheets": "taskbar", "keyboard": "windows"}      # a part an entry doesn't have wears that one's
DEFAULTS = {"taskbar": "solid", "launcher": "matte", "sheets": "solid", "windows": "clear", "keyboard": "clear"}
LEGACY = {"noise": "none"}          # backdrop.style's sharp wallpaper with grain (before 1.2): now Clear

# What a place adds to its material (settings `material_places.<area>`, `material_places.<display id>.<area>`):
#   readable   keep text readable: just enough of the screen's darkest (lightest) surface over the material for text to
#              reach 4.5:1 over whatever can lie behind it; nothing over a material that hides what's behind
#   tint       a colour: "" (the material's own), one of the palette's (TINTS) or #rrggbb
#   amount     how much of it, 0..1 (None: TINT_AMOUNT, or Liquid glass's own)
#   frost      Liquid glass: how blurred what's behind is, px (None: its own)
#   outline    the keys' outline, 0..1 (None: their own)
#   material   the keys' own material ("": none, they're a light fill over the keyboard's), one that hides what's behind
# "keys" are the on-screen keyboard's keys, over its material.
AREAS = ("taskbar", "taskbar_docked", "launcher", "sheets", "windows", "keyboard", "keys")
MODIFIERS = {"readable": True, "tint": "", "amount": None, "frost": None, "outline": None, "material": ""}
TINTS = ("surface", "accent", "primary", "tertiary")
TINT_AMOUNT = 0.25
FROST_MAX = 24.0

LIQUID_DESC = "A lens: what's behind it bends at the rim."
# Liquid glass's own tint and frost on a surface that carries text ("card": the reference's GlassCard), light and dark:
# (colour, how much, frost). qml/Atom/LiquidGlass.qml and pkg/atom-glass/src/card.h have the same (tests hold them to it).
CARD = {True: ("#ffffff", 0.85, 3.0), False: ("#282828", 0.62, 3.0)}
# ...and KWin draws that one under app windows
WINDOW_LIQUID = {"glass": "card"}
# The least an app's own fill covers of what's behind it where Atom sets that fill (atom/apps.py GLASS_FILLS)
APP_FILL = 0.3
WINDOWS = STATE / "window-materials.json"
WINDOWS_FORMAT = 1


def valid(name):
    """A material id (legacy names mapped): Atom's own or one of yours that is built, else None."""
    name = LEGACY.get(name, name)
    return name if name in MATERIALS or name in material_kit.user_ids() else None


def _bare(name):
    return re.sub(r"[^a-z0-9]", "", str(name).lower())


def find(name):
    """What a person types, as an id: a name on the Theme page (Blur, Sanded glass, Clear; the case and the spaces don't
    matter) before an id, as the id of Blur is `clear`. None: no such material."""
    have = {mid: m[0] for mid, m in MATERIALS.items()} | {mid: i.get("name", mid) for mid, i in material_kit.infos().items() if mid not in MATERIALS}
    return next((mid for mid, n in have.items() if _bare(n) == _bare(name) and valid(mid)), None) or valid(str(name).lower()) or valid(name)


def name_of(mid):
    return MATERIALS[mid][0] if mid in MATERIALS else material_kit.infos().get(mid, {}).get("name", mid)


def ids():
    """Every material there is: Atom's own (the Theme page's order), then yours by name."""
    return list(MATERIALS) + [m for m in material_kit.infos() if m not in MATERIALS]


def catalog(cfg=None):
    """Every material for the Theme page and `rice.py material list`, in order: {id, name, desc, kind, builtin,
    author, params (each with its value now)}."""
    cfg = util.settings() if cfg is None else cfg
    infos = material_kit.infos()
    out = []
    for mid in ids():
        if mid == "liquid":
            name, kind, _ = MATERIALS[mid]
            out.append({"id": mid, "name": name, "desc": LIQUID_DESC, "kind": kind, "builtin": True, "author": "",
                        "params": []})
            continue
        i = infos.get(mid)
        if not i:
            continue
        vals = material_kit.params(mid, cfg)
        out.append({"id": mid, "name": i["name"], "desc": i["description"], "kind": i["kind"],
                    "builtin": bool(i.get("builtin")), "author": i.get("author", ""),
                    "animated": bool(i.get("animated")),
                    "params": [dict(p, value=vals.get(p["id"], p["default"])) for p in i["params"]]})
    return out


def worn(ss=None, cfg=None):
    """{material id: [(connector, part)]} for every material a screen wears now."""
    from . import screens
    cfg = util.settings() if cfg is None else cfg
    ss = screens.screens(cfg) if ss is None else ss
    out = {}
    for s in ss:
        for part, mid in of(s["id"], cfg, main_id(ss)).items():
            out.setdefault(mid, []).append((s["name"], part))
    return out


def forget(mid):
    """Takes material `mid` off every screen's own entry (each part falls back as if never picked there: to the
    main screen's, the old settings, the defaults). For removing a material. Returns whether any entry changed."""
    changed = False
    with util.edit_settings() as cfg:
        table = cfg.get("materials") if isinstance(cfg.get("materials"), dict) else {}
        for i, e in list(table.items()):
            if isinstance(e, dict) and mid in e.values():
                table[i] = {k: v for k, v in e.items() if v != mid}
                changed = True
        if isinstance(cfg.get("material_params"), dict) and mid in cfg["material_params"]:
            cfg["material_params"] = {k: v for k, v in cfg["material_params"].items() if k != mid}
            changed = True
    return changed


def legacy(cfg):
    """The parts as the settings before per-screen materials had them (bar.style, backdrop.style)."""
    out = dict(DEFAULTS)
    bar = valid(((cfg.get("bar") or {}).get("style")) or "")
    bd = valid(((cfg.get("backdrop") or cfg.get("blur") or {}).get("style")) or "")
    if bar:
        out["taskbar"] = out["sheets"] = bar
    if bd:
        out["launcher"] = bd
    return out


def of(display_id, cfg=None, main_id=None):
    """Screen `display_id`'s materials {part: id}: its own, else the main screen's, else the old settings (see the
    module docstring)."""
    cfg = util.settings() if cfg is None else cfg
    table = cfg.get("materials") if isinstance(cfg.get("materials"), dict) else {}
    out = legacy(cfg)
    for i in (main_id, display_id):
        if i and isinstance(table.get(i), dict):
            out.update(entry(table[i]))
    return out


def entry(e):
    """The parts a screen's entry (settings, a saved look) says, by their materials that are there: the panels and the
    keyboard of one from before they had their own wear its taskbar's and its windows'."""
    m = {p: valid(e.get(p) or "") for p in PARTS}
    return {p: v for p, v in ((p, m[p] or (m[FOLLOWS[p]] if p in FOLLOWS and p not in e else None)) for p in PARTS) if v}


def main_id(ss):
    return next((s["id"] for s in ss if s.get("main")), ss[0]["id"] if ss else None)


def of_screens(ss, cfg=None):
    """{display id: {part: id}} for the screens `ss` (screens.screens())."""
    cfg = util.settings() if cfg is None else cfg
    m = main_id(ss)
    return {s["id"]: of(s["id"], cfg, m) for s in ss}


def under_apps(ss, cfg=None, theme=None):
    """Do the apps' windows wear a glass that shows what's behind (Liquid glass, Clear)? The main screen's say: an app's
    own colours are the same on every screen. No in a light theme: there the glass is light, and the apps that keep their
    dark colours need their own fill."""
    theme = util.load_json(STATE / "palette.json", {}) if theme is None else theme
    mats = of_screens(ss, cfg).get(main_id(ss)) or {}
    return mats.get("windows") in ("liquid", "none") and theme.get("_scheme") != "light"


def choose(name, parts, ids, ss):
    """Wear `name` on `parts` of the screens `ids` (wear())."""
    name = valid(name)
    if not name:
        raise ValueError("no such material")
    return wear({p: name for p in [p for p in parts if p in PARTS] or PARTS}, ids, ss)


def wear(want, ids, ss):
    """Wear `want` ({part: material}) on the screens `ids` (display ids). Every screen plugged in gets an entry of its
    own first (what it wears now), so this pick changes only what it names. Returns the new table."""
    with util.edit_settings() as cfg:
        eff = util.settings()
        table = dict(cfg.get("materials") or {}) if isinstance(cfg.get("materials"), dict) else {}
        for i, now in of_screens(ss, eff).items():
            table[i] = dict(now, **entry(table.get(i) or {}))
        for i in ids:
            table[i] = dict(table.get(i) or of(i, eff, main_id(ss)), **want)
        cfg["materials"] = table
    return table


# ------------------------------------------------------------------------------------------- what a place adds
def _number(v, hi):
    """A number from 0 to `hi`, or None (no choice of its own)."""
    if isinstance(v, bool) or not isinstance(v, (int, float)) or v != v:
        return None
    return round(min(hi, max(0.0, float(v))), 4)


def _tint(v):
    s = str(v or "").strip().lower()
    if s in TINTS or len(s) == 7 and s.startswith("#") and all(c in "0123456789abcdef" for c in s[1:]):
        return s
    return ""


def _area(area):
    if area not in AREAS:
        raise ValueError(f"no place {area!r} ({', '.join(AREAS)})")
    return area


def _hides(v):
    """A material that hides what's behind it (what keys can be made of), or ""."""
    name = valid(str(v or ""))
    info = material_kit.infos().get(name) or {}
    return name if info.get("kind") in ("opaque", "wallpaper") else ""


_READ = {"readable": lambda v: v if isinstance(v, bool) else True, "tint": _tint, "amount": lambda v: _number(v, 1.0),
         "frost": lambda v: _number(v, FROST_MAX), "outline": lambda v: _number(v, 1.0), "material": _hides}


def _entry(table, *keys):
    for k in keys:
        table = table.get(k) if isinstance(table, dict) else None
    return table if isinstance(table, dict) else {}


def _places(cfg):
    """The table of what the places add. Before 2.0's alpha 3 it was `surface_modifiers` (one for every screen, a 0 or
    "" in it meaning nothing chosen): what was chosen there, until the first change writes this one."""
    if isinstance(cfg.get("material_places"), dict):
        return cfg["material_places"]
    out = {}
    for area, e in _entry(cfg, "surface_modifiers").items():
        if area in AREAS and isinstance(e, dict):
            now = {"readable": False} if e.get("adaptive") is False else {}
            if e.get("tint") and e.get("tintAlpha"):
                now.update(tint=e["tint"], amount=e["tintAlpha"])
            if e.get("frost"):
                now["frost"] = e["frost"]
            out[area] = now
    return {a: e for a, e in out.items() if e}


@contextlib.contextmanager
def _edit_places():
    with util.edit_settings() as cfg:
        table = dict(_places(cfg))
        yield table
        cfg.pop("surface_modifiers", None)
        cfg["material_places"] = {k: e for k, e in table.items() if e}


def modifiers(area, cfg=None, display=None):
    """What `area` (AREAS) adds to its material on screen `display` (its id; None: what holds on every screen)."""
    table = _places(util.settings() if cfg is None else cfg)
    raw = dict(_entry(table, _area(area)), **(_entry(table, display, area) if display else {}))
    return {k: _READ[k](raw[k]) if k in raw else v for k, v in MODIFIERS.items()}


def all_modifiers(cfg=None, display=None):
    cfg = util.settings() if cfg is None else cfg
    return {a: modifiers(a, cfg, display) for a in AREAS}


def is_modified(area, cfg=None, display=None):
    """True when `area` is anything but its material as it comes."""
    return modifiers(area, cfg, display) != MODIFIERS


def chosen(display, cfg=None):
    """What's chosen for the places on screen `display`: {area: {key: value}}, only what isn't as it comes (a saved
    look keeps it)."""
    now = all_modifiers(cfg, display)
    out = {a: {k: v for k, v in m.items() if v != MODIFIERS[k]} for a, m in now.items()}
    return {a: e for a, e in out.items() if e}


def wear_chosen(cfg, display, saved):
    """`saved` (chosen()) back on screen `display`, in the user's settings `cfg`: every place it doesn't name is as its
    material comes there."""
    table = dict(_places(cfg))
    own = {a: _own(table, a, saved.get(a)) for a in AREAS}
    table[display] = {a: e for a, e in own.items() if e}
    cfg.pop("surface_modifiers", None)
    cfg["material_places"] = {k: e for k, e in table.items() if e}


def _own(table, area, saved):
    """What a screen must say for `area` to be just as `saved` has it, whatever holds on every screen."""
    e = saved if isinstance(saved, dict) else {}
    want = {k: _READ[k](e[k]) if k in e else v for k, v in MODIFIERS.items()}
    shared = {k: _READ[k](v) for k, v in _entry(table, area).items() if k in MODIFIERS}
    return {k: v for k, v in want.items() if v != shared.get(k, MODIFIERS[k])}


def _parse(key, value):
    s = str(value).strip().lower()
    if key not in MODIFIERS:
        raise ValueError(f"no such choice {key!r} ({', '.join(MODIFIERS)})")
    if key == "readable":
        if s not in ("true", "on", "yes", "1", "false", "off", "no", "0"):
            raise ValueError("readable is on or off")
        return s in ("true", "on", "yes", "1")
    if s in ("", "none", "auto", "default"):
        return MODIFIERS[key]
    if key == "tint":
        if not _tint(s):
            raise ValueError(f"tint is {', '.join(TINTS)}, #rrggbb or auto")
        return _tint(s)
    if key == "material":
        if not _hides(s):
            raise ValueError("the keys' own material is one that hides what's behind it, or auto")
        return _hides(s)
    try:
        v = _number(float(s), FROST_MAX if key == "frost" else 1.0)
    except ValueError:
        v = None
    if v is None:
        raise ValueError(f"{key} is a number from 0 to {FROST_MAX if key == 'frost' else 1:g}, or auto")
    return v


def set_modifier(area, key, value, display=None):
    """One choice for `area`: on screen `display`, or on every screen (the screens' own answer to it goes)."""
    v = _parse(key, value)
    _area(area)
    with _edit_places() as table:
        if display:
            table[display] = dict(_entry(table, display), **{area: dict(_entry(table, display, area), **{key: v})})
        else:
            for i in [k for k in table if k not in AREAS]:
                own = {k: x for k, x in _entry(table, i, area).items() if k != key}
                table[i] = {a: e for a, e in dict(_entry(table, i), **{area: own}).items() if e}
            table[area] = dict(_entry(table, area), **{key: v})
    if area == "windows":
        refresh_windows()
    return modifiers(area, None, display)


def reset_modifiers(area, display=None):
    """`area` back to its material as it comes, on one screen or on every one."""
    _area(area)
    with _edit_places() as table:
        if display:
            # (where every screen has something, this one says it doesn't)
            here = {k: MODIFIERS[k] for k in _entry(table, area) if k in MODIFIERS}
            table[display] = {a: e for a, e in dict(_entry(table, display), **{area: here}).items() if e}
        else:
            table.pop(area, None)
            for i in [k for k in table if k not in AREAS]:
                table[i] = {a: e for a, e in _entry(table, i).items() if a != area}
    if area == "windows":
        refresh_windows()
    return modifiers(area, None, display)


# ------------------------------------------------------------------------------------------- mixes
MIX_NAME = 20           # characters
MIXABLE = ("readable", "tint", "amount", "frost")       # (the rest is the keys')


def _part(area):
    """The part whose material `area` shows; the keyboard's keys aren't one: they lie over its."""
    part = "taskbar" if _area(area) == "taskbar_docked" else area
    if part not in PARTS:
        raise ValueError("a mix is for a place, not for the keys on it")
    return part


def mixes(cfg=None):
    """[{id, name, material, adds}], in the order they were saved; one whose material is gone is left out."""
    table = (util.settings() if cfg is None else cfg).get("material_mixes")
    out = []
    for i, m in (table.items() if isinstance(table, dict) else ()):
        mat = valid(str(m.get("material") or "")) if isinstance(m, dict) else None
        if mat:
            adds = m.get("adds") if isinstance(m.get("adds"), dict) else {}
            adds = {k: _READ[k](adds[k]) for k in MIXABLE if k in adds}
            out.append({"id": i, "name": str(m.get("name") or i), "material": mat,
                        "adds": {k: v for k, v in adds.items() if v != MODIFIERS[k]}})
    return out


def save_mix(name, area, display, ss):
    """What `area` wears on screen `display`, under `name` (one of that name is saved over). Returns the mix."""
    name = " ".join(str(name).split())[:MIX_NAME].strip()
    if not name:
        raise ValueError("a mix needs a name")
    cfg = util.settings()
    adds = {k: v for k, v in chosen(display, cfg).get(area, {}).items() if k in MIXABLE}
    mix = {"name": name, "material": of(display, cfg, main_id(ss))[_part(area)], "adds": adds}
    with util.edit_settings() as mine:
        table = mine.get("material_mixes") if isinstance(mine.get("material_mixes"), dict) else {}
        mid = next((i for i, m in table.items() if isinstance(m, dict) and str(m.get("name")).lower() == name.lower()), None)
        if not mid:
            base = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-") or "mix"
            mid = next(i for i in [base] + [f"{base}-{n}" for n in range(2, len(table) + 3)] if i not in table)
        mine["material_mixes"] = dict(table, **{mid: mix})
    return dict(mix, id=mid)


def wear_mix(mid, area, display, ss):
    """Mix `mid` on `area` of screen `display`, or of every one (None): its material, and only its choices."""
    mix = next((m for m in mixes() if m["id"] == mid), None)
    if not mix:
        raise ValueError(f"no mix {mid!r}")
    choose(mix["material"], [_part(area)], [display] if display else [s["id"] for s in ss], ss)
    with _edit_places() as table:
        if display:
            table[display] = {a: e for a, e in dict(_entry(table, display), **{area: _own(table, area, mix["adds"])}).items() if e}
        else:
            for i in [k for k in table if k not in AREAS]:
                table[i] = {a: e for a, e in _entry(table, i).items() if a != area}
            table[area] = mix["adds"]
    return mix


def remove_mix(mid):
    with util.edit_settings() as cfg:
        table = cfg.get("material_mixes")
        if not isinstance(table, dict) or mid not in table:
            return False
        cfg["material_mixes"] = {i: m for i, m in table.items() if i != mid}
    return True


def tint_color(tint, p):
    """A tint's colour in palette `p` (TINTS or #rrggbb; "" for none)."""
    c = lambda k: p.get(k) or tokens.FALLBACK.get(k, "#000000")
    if tint == "accent":
        return palette.mix_srgb(c("surface_lowest"), c("primary"), 0.25)
    return {"surface": c("surface_lowest"), "primary": c("primary"), "tertiary": c("tertiary")}.get(tint, tint)


def cover(under, over, a):
    """`over` at opacity `a` on `under`, as it's drawn (colours blend in sRGB)."""
    return palette.mix_srgb(under, over, max(0.0, min(1.0, a)))


def readable(p, behind, fill=0.0):
    """How much of the palette's darkest surface (`surface_lowest`; the lightest, in a light one) must lie over `behind`
    (#rrggbb: the worst that can show there) for the text on it to reach 4.5:1, and the dim text 3:1. `fill`: what
    the surface already covers with that colour itself. The shell's own: Prefs.readable (tests hold the two together)."""
    c = lambda k: p.get(k) or tokens.FALLBACK.get(k, "#000000")
    base = c("surface_lowest")
    def reads(a):
        bg = cover(cover(behind, base, a), base, fill)
        return palette.contrast(c("on_surface"), bg) >= 4.5 and palette.contrast(c("on_surface_variant"), bg) >= 3.0
    if reads(0.0):
        return 0.0
    lo, hi = 0.0, 0.94
    for _ in range(12):
        mid = (lo + hi) / 2
        lo, hi = (lo, mid) if reads(mid) else (mid, hi)
    return round(hi, 4)


# ------------------------------------------------------------------------------------------- the windows
def window_contract(ss, pals, cfg=None):
    """What KWin's atom_glass effect draws under app windows, per output (connector): the windows' material on
    that screen, how it lies there (veil, grain), what the place adds (`tint`, `tintAlpha`: its colour, and what keeps
    text readable), the palette's colours and the pictures it reads (`frost`, `wallpaper`), its parameters, and for one
    of yours its KWin build (`shader`: the effect compiles it). The effect reads it again whenever the file changes.
    pals: {connector: palette}.
      - Blur (`clear`): `mode` -1 and no shader, KWin's blur stays (its shader only when there's a tint to draw).
      - Clear (`none`, `kind: "transparent"`): `transparent: true`, `mode` -1: atom_glass captures the sharp
        background before KWin's blur and puts it back, so Clear windows have no blur at all.
      - Sanded glass (`matte`, `kind: "live"`, `grain: 0.05`): its grain over KWin's live blur.
      - Liquid glass (`liquid`): `mode` -1 + `liquid: {glass: "card"}`, with the place's own colour, amount and frost
        (`color`, `amount`, `frost`) where it has them, and the tint (`tint`, `tintAlpha`) over the glass's.
    `opaque`: the field hides what's behind it (`opaque` and `wallpaper` kinds; false for `live` and `transparent`)."""
    cfg = util.settings() if cfg is None else cfg
    m = main_id(ss)
    infos = material_kit.infos()
    out = {}
    for s in ss:
        p = pals.get(s["name"]) or {}
        light = p.get("_scheme") == "light"
        mat = of(s["id"], cfg, m)["windows"]
        mod = modifiers("windows", cfg, s["id"])
        i = infos.get(mat)
        kind = i.get("kind") if i else ("live" if mat == "liquid" else "opaque")
        look = i.get("windows") if i else None
        tint, alpha = window_tint(mat, kind, mod, p, light)
        # (a live material draws nothing of its own under windows: its shader only when there's a tint to draw)
        shaded = look or (kind == "live" and mat != "liquid" and alpha > 0.001)
        frost = (p.get("_glassFull") or "") if look and i["frost"] else ""
        wall = (p.get("_wallFit") or "") if look and i["wallpaper"] else ""
        mode = MATERIALS[mat][2] if shaded and mat in MATERIALS else None
        o = out[s["name"]] = {
            "material": mat, "mode": mode if mode is not None else -1, "light": light,
            "opaque": kind in ("opaque", "wallpaper"),
            "transparent": kind == "transparent",
            "veil": look["veil"] if look else 0.0, "grain": look["grain"] if look else 0.0,
            "picture": frost if mode == 3 and i and i["frost"] else wall if mode == 4 and i and i["wallpaper"] else "",
            **{k: p.get(k, tokens.FALLBACK.get(k, "#000000"))
               for k in ("surface_lowest", "surface_high", "primary", "secondary", "tertiary")},
        }
        if alpha > 0.001:
            o["tint"], o["tintAlpha"] = tint, alpha
        if shaded:
            if look and i["frost"]:
                o["frost"] = frost
            if look and i["wallpaper"]:
                o["wallpaper"] = wall
            if i and i["params"]:
                o["params"] = material_kit.param_vector(mat, cfg)
            if i and not i.get("builtin"):
                o["shader"] = i["kwin"]
        if mat == "liquid":
            o["liquid"] = dict(WINDOW_LIQUID)
            for k, v in (("color", tint_color(mod["tint"], p)), ("amount", mod["amount"]), ("frost", mod["frost"])):
                if v not in ("", None):
                    o["liquid"][k] = v
            if alpha > 0.001:
                o["liquid"].update(tint=tint, tintAlpha=alpha)
    return {"format": WINDOWS_FORMAT, "radius": tokens.TOKENS["radius"]["md"], "fade": kde.wallpaper_fade(),
            "exclude": ["atom-settings", "systemsettings", "org.kde.plasmashell", "plasmashell"], "outputs": out}


def window_tint(mat, kind, mod, p, light):
    """(colour, alpha) of what lies over the windows' material: the place's tint (Liquid glass takes that as its own:
    not here), then what keeps text readable over a bright window behind, under an app's own fill (APP_FILL). Blur
    and Sanded glass keep none: the apps' own fills are heavy there (atom/apps.py)."""
    behind = "#000000" if light else "#ffffff"
    base = p.get("surface_lowest") or tokens.FALLBACK["surface_lowest"]
    amount = TINT_AMOUNT if mod["amount"] is None else mod["amount"]
    tint, alpha = (tint_color(mod["tint"], p), amount) if mod["tint"] and mat != "liquid" else (base, 0.0)
    if mat == "liquid":
        colour, amount, _ = CARD[light]
        behind = cover(behind, tint_color(mod["tint"], p) or colour, amount if mod["amount"] is None else mod["amount"])
    elif kind != "transparent":
        return tint, alpha
    need = readable(p, cover(behind, tint, alpha), APP_FILL) if mod["readable"] else 0.0
    if need <= 0.001:
        return tint, alpha
    total = need + alpha * (1 - need)
    return palette.mix_srgb(tint, base, need / total), round(total, 4)


def write_windows(ss, pals, cfg=None):
    """The windows' file for KWin, after bringing your materials' builds up to date (material_kit.sync: cheap
    when nothing changed; a material that no longer builds is left out, and the screens wearing it fall back)."""
    try:
        material_kit.sync()
    except Exception as e:      # (a material must never stop a re-theme)
        util.warn("materials not synced: %s", e)
    path = os.environ.get("ATOM_WINDOW_MATERIALS") or str(WINDOWS)
    return util.write_if_changed(path, json.dumps(window_contract(ss, pals, cfg), indent=2) + "\n")


def refresh_windows(ss=None, cfg=None):
    """The windows' file again, from the palettes as they are (a material's build or parameters changed: nothing
    else needs redoing)."""
    from . import screens
    cfg = util.settings() if cfg is None else cfg
    ss = screens.screens(cfg) if ss is None else ss
    pals = {s["name"]: util.load_json(STATE / f"palette-{s['name']}.json") or {} for s in ss}
    return write_windows(ss, pals, cfg)


# ------------------------------------------------------------------------------------------- applying
def apply(ss=None, cfg=None):
    """After a pick: each palette's `_materials` (the shell and the bars read them live) and the windows' file for
    KWin. Returns how many palettes changed."""
    from . import screens
    cfg = util.settings() if cfg is None else cfg
    ss = screens.screens(cfg) if ss is None else ss
    mats = of_screens(ss, cfg)
    pals, changed = {}, 0
    for s in ss:
        f = STATE / f"palette-{s['name']}.json"
        p = util.load_json(f)
        if not isinstance(p, dict):
            continue
        if p.get("_materials") != mats[s["id"]]:
            p = dict(p, _materials=mats[s["id"]])
            changed += util.write_if_changed(f, json.dumps(p, indent=2) + "\n")
        pals[s["name"]] = p
    write_windows(ss, pals, cfg)
    from . import apps
    try:
        apps.windows_changed(under_apps(ss, cfg))
    except Exception as e:      # (no Zen, no theme yet: the pick stands)
        util.warn("materials: the apps' fills: %s", e)
    return changed
