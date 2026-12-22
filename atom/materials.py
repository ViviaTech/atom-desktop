"""Surface materials: what each screen's taskbar islands, launcher (and power page) and windows are made of.
Windows means apps, the on-screen keyboard, notifications, the game menu and Atom Settings.

Seven built in, in three kinds, and the ones people add (`rice.py material add`, ~/.config/atom-plasma/materials):
  opaque     solid (Solid), satin (Satin), aurora (Aurora): nothing behind shows through
  wallpaper  matte (Sanded glass: the wallpaper blurred), none (Clear: the wallpaper itself): the wallpaper
             shows, never the windows behind
  live       clear (Blur: KWin's live blur of whatever is behind), liquid (Liquid glass): windows behind show
Each is a field as big as the screen, and every surface shows its own cut of it, so one material looks the same on
every surface of a screen. All but Liquid glass are plugins: one GLSL function in Atom's frame, with a manifest
(qml/Atom/materials/README.md; atom/material_kit.py reads, checks and builds them).

Each screen (display id) keeps three plain values, one per part (settings materials.<display id> =
{taskbar, launcher, windows}). Nothing links or overrides them. The Theme page's "All screens" and its
"Wear it on" chips only choose what one pick writes. A screen with no entry wears the main screen's, so a new
screen mirrors the main one. With no entries at all, the old settings apply: bar.style, backdrop.style, and
Blur for the windows (how they looked before). The first pick writes an entry for every screen plugged in,
so a later pick never changes a screen it wasn't made on.

Every palette carries its screen's three (`_materials`) for the shell (Prefs.material(), Atom Material). The
windows' part also goes to KWin (WINDOWS, window-materials.json): pkg/atom-glass draws it under each app window
on that screen. A material's parameters (settings material_params.<id>) are its own, the same on every screen.
"""
import json
import os

from . import kde, material_kit, tokens, util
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
PARTS = ("taskbar", "launcher", "windows")
DEFAULTS = {"taskbar": "solid", "launcher": "matte", "windows": "clear"}
LEGACY = {"noise": "none"}          # backdrop.style's sharp wallpaper with grain (before 1.2): now Clear

# Composable local surface modifiers (settings `surface_modifiers.<area>`): explicit per-area layers over the
# pure base material (never baked silently into a material shader). Areas can layer an adaptive readability scrim
# (default on for `taskbar_docked` only), a fixed scrim, a hue/colour tint, or extra Liquid Glass frost.
MODIFIER_AREAS = ("taskbar", "taskbar_docked", "launcher", "windows", "sheets")
MODIFIER_DEFAULTS = {
    "taskbar": {"adaptive": False, "scrim": 0.0, "tint": "", "tintAlpha": 0.0, "frost": 0.0},
    "taskbar_docked": {"adaptive": True, "scrim": 0.0, "tint": "", "tintAlpha": 0.0, "frost": 0.0},
    "launcher": {"adaptive": False, "scrim": 0.0, "tint": "", "tintAlpha": 0.0, "frost": 0.0},
    "windows": {"adaptive": False, "scrim": 0.0, "tint": "", "tintAlpha": 0.0, "frost": 0.0},
    "sheets": {"adaptive": False, "scrim": 0.0, "tint": "", "tintAlpha": 0.0, "frost": 0.0},
}
MODIFIER_TINTS = ("", "surface", "accent", "primary", "tertiary")

# How the windows wear each material under an app (the KWin underlay; the app's own translucency lies over it):
# each manifest's "windows" (the veil of the screen's darkest surface over the field, and the grain), or none at
# all (Blur: KWin's blur stays; Clear: sharp transparent bypass; Liquid glass: unified glass below).
LIQUID_DESC = "Glass that bends what's behind it at its rim, windows included."
# Liquid glass under an app: KWin draws Atom's unified Liquid Glass (`pkg/atom-glass/src/card.h`, matching
# `LiquidGlass.qml`'s `"glass"` mode bit-for-bit) over what really lies behind the window.
WINDOW_LIQUID = {"glass": "glass"}
WINDOWS = STATE / "window-materials.json"
WINDOWS_FORMAT = 1


def valid(name):
    """A material id (legacy names mapped): Atom's own or one of yours that is built, else None."""
    name = LEGACY.get(name, name)
    return name if name in MATERIALS or name in material_kit.user_ids() else None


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
    cfg = util.user_settings()
    table = cfg.get("materials") if isinstance(cfg.get("materials"), dict) else {}
    changed = False
    for i, e in list(table.items()):
        if isinstance(e, dict) and mid in e.values():
            table[i] = {k: v for k, v in e.items() if v != mid}
            changed = True
    if isinstance(cfg.get("material_params"), dict) and mid in cfg["material_params"]:
        cfg["material_params"] = {k: v for k, v in cfg["material_params"].items() if k != mid}
        changed = True
    if changed:
        cfg["materials"] = table
        util.save_settings(cfg)
    return changed


def legacy(cfg):
    """The parts as the settings before per-screen materials had them (bar.style, backdrop.style)."""
    out = dict(DEFAULTS)
    bar = valid(((cfg.get("bar") or {}).get("style")) or "")
    bd = valid(((cfg.get("backdrop") or cfg.get("blur") or {}).get("style")) or "")
    if bar:
        out["taskbar"] = bar
    if bd:
        out["launcher"] = bd
    return out


def of(display_id, cfg=None, main_id=None):
    """Screen `display_id`'s three materials {taskbar, launcher, windows}: its own, else the main screen's,
    else the old settings (see the module docstring)."""
    cfg = util.settings() if cfg is None else cfg
    table = cfg.get("materials") if isinstance(cfg.get("materials"), dict) else {}
    base = legacy(cfg)
    main = table.get(main_id) if main_id else None
    if isinstance(main, dict):
        base.update({p: valid(main.get(p) or "") or base[p] for p in PARTS})
    own = table.get(display_id)
    if isinstance(own, dict):
        base.update({p: valid(own.get(p) or "") or base[p] for p in PARTS})
    return base


def main_id(ss):
    return next((s["id"] for s in ss if s.get("main")), ss[0]["id"] if ss else None)


def of_screens(ss, cfg=None):
    """{display id: {taskbar, launcher, windows}} for the screens `ss` (screens.screens())."""
    cfg = util.settings() if cfg is None else cfg
    m = main_id(ss)
    return {s["id"]: of(s["id"], cfg, m) for s in ss}


def choose(name, parts, ids, ss):
    """Wear `name` on `parts` of the screens `ids` (display ids). Every screen plugged in gets an entry of its
    own first (what it wears now), so this pick changes only what it names. Returns the new table."""
    name = valid(name)
    if not name:
        raise ValueError("no such material")
    parts = [p for p in parts if p in PARTS] or list(PARTS)
    cfg = util.user_settings()
    eff = util.settings()
    table = dict(cfg.get("materials") or {}) if isinstance(cfg.get("materials"), dict) else {}
    for i, now in of_screens(ss, eff).items():
        table[i] = dict(now, **{k: v for k, v in (table.get(i) or {}).items() if k in PARTS and valid(v)})
    for i in ids:
        table[i] = dict(table.get(i) or of(i, eff, main_id(ss)), **{p: name for p in parts})
    cfg["materials"] = table
    util.save_settings(cfg)
    return table


# ------------------------------------------------------------------------------------------- composable modifiers
def _clamp_float(v, lo, hi, default):
    if isinstance(v, bool) or not isinstance(v, (int, float)) or v != v:
        return default
    return round(min(hi, max(lo, float(v))), 4)


def _valid_tint(v):
    s = str(v or "").strip()
    if s in MODIFIER_TINTS:
        return s
    if len(s) == 7 and s.startswith("#") and all(c in "0123456789abcdefABCDEF" for c in s[1:]):
        return s.lower()
    return ""


def modifiers(area, cfg=None):
    """Effective composable local surface modifiers for `area` (MODIFIER_AREAS)."""
    if area not in MODIFIER_AREAS:
        raise ValueError(f"no surface area {area!r} (areas: {', '.join(MODIFIER_AREAS)})")
    cfg = util.settings() if cfg is None else cfg
    base = dict(MODIFIER_DEFAULTS[area])
    raw = (cfg.get("surface_modifiers") or {}).get(area)
    if not isinstance(raw, dict):
        return base
    if isinstance(raw.get("adaptive"), bool):
        base["adaptive"] = raw["adaptive"]
    base["scrim"] = _clamp_float(raw.get("scrim"), 0.0, 1.0, base["scrim"])
    base["tint"] = _valid_tint(raw.get("tint")) if "tint" in raw else base["tint"]
    base["tintAlpha"] = _clamp_float(raw.get("tintAlpha"), 0.0, 1.0, base["tintAlpha"])
    base["frost"] = _clamp_float(raw.get("frost"), 0.0, 24.0, base["frost"])
    return base


def all_modifiers(cfg=None):
    cfg = util.settings() if cfg is None else cfg
    return {a: modifiers(a, cfg) for a in MODIFIER_AREAS}


def is_locally_modified(area, cfg=None):
    """True when `area` has any active local layer/override on top of the base material."""
    m = modifiers(area, cfg)
    return bool(m["adaptive"] or m["scrim"] > 0.001 or (m["tint"] and m["tintAlpha"] > 0.001) or m["frost"] > 0.01)


def set_modifier(area, key, value):
    """Set one composable modifier key on `area` in settings.json (`surface_modifiers.<area>`)."""
    if area not in MODIFIER_AREAS:
        raise ValueError(f"no surface area {area!r} (areas: {', '.join(MODIFIER_AREAS)})")
    if key not in MODIFIER_DEFAULTS[area]:
        raise ValueError(f"no modifier {key!r} (keys: {', '.join(MODIFIER_DEFAULTS[area])})")
    if key == "adaptive":
        if isinstance(value, bool):
            parsed = value
        elif str(value).lower() in ("true", "on", "yes", "1"):
            parsed = True
        elif str(value).lower() in ("false", "off", "no", "0"):
            parsed = False
        else:
            raise ValueError("adaptive must be true or false")
    elif key == "tint":
        s = "" if str(value).lower() in ("", "none", "off", "default") else _valid_tint(value)
        if str(value).lower() not in ("", "none", "off", "default") and not s:
            raise ValueError("tint must be surface, accent, primary, tertiary, #rrggbb, or none")
        parsed = s
    elif key in ("scrim", "tintAlpha"):
        try:
            parsed = _clamp_float(float(value), 0.0, 1.0, 0.0)
        except (TypeError, ValueError):
            raise ValueError(f"{key} must be a number from 0 to 1") from None
    else:  # frost
        try:
            parsed = _clamp_float(float(value), 0.0, 24.0, 0.0)
        except (TypeError, ValueError):
            raise ValueError("frost must be a number from 0 to 24") from None
    util.hold_lock()
    cfg = util.user_settings()
    table = dict(cfg.get("surface_modifiers") or {}) if isinstance(cfg.get("surface_modifiers"), dict) else {}
    entry = dict(table.get(area) or {}) if isinstance(table.get(area), dict) else {}
    entry[key] = parsed
    table[area] = entry
    cfg["surface_modifiers"] = table
    util.save_settings(cfg)
    if area == "windows":
        refresh_windows()
    return modifiers(area)


def reset_modifiers(area):
    """Clear every local modifier on `area` back to pure unmodified material (adaptive=false, scrim/tint/frost=0)."""
    if area not in MODIFIER_AREAS:
        raise ValueError(f"no surface area {area!r} (areas: {', '.join(MODIFIER_AREAS)})")
    util.hold_lock()
    cfg = util.user_settings()
    table = dict(cfg.get("surface_modifiers") or {}) if isinstance(cfg.get("surface_modifiers"), dict) else {}
    # For areas whose default has adaptive=True (taskbar_docked), store explicit pure override so reset means pure.
    if MODIFIER_DEFAULTS[area].get("adaptive"):
        table[area] = {"adaptive": False, "scrim": 0.0, "tint": "", "tintAlpha": 0.0, "frost": 0.0}
    else:
        table.pop(area, None)
    cfg["surface_modifiers"] = table
    util.save_settings(cfg)
    if area == "windows":
        refresh_windows()
    return modifiers(area)


def _combine_tint(c1, a1, c2, a2):
    """Compose two sRGB hex tint/scrim layers (bottom c1@a1, top c2@a2) into (hex, alpha)."""
    a1 = max(0.0, min(1.0, float(a1 or 0.0)))
    a2 = max(0.0, min(1.0, float(a2 or 0.0)))
    if a1 <= 0.001 and a2 <= 0.001:
        return "", 0.0
    if a1 <= 0.001 or not c1:
        return c2, round(a2, 4)
    if a2 <= 0.001 or not c2:
        return c1, round(a1, 4)
    from . import palette
    out_a = a2 + a1 * (1.0 - a2)
    t = a2 / out_a
    return palette.mix_srgb(c1, c2, t), round(out_a, 4)


def _resolve_tint(tint_key, p):
    if tint_key == "surface":
        return p.get("surface_lowest", tokens.FALLBACK.get("surface_lowest", "#0d0f18"))
    if tint_key == "primary":
        return p.get("primary", tokens.FALLBACK.get("primary", "#7aa2f7"))
    if tint_key == "tertiary":
        return p.get("tertiary", p.get("primary", tokens.FALLBACK.get("tertiary", "#7dcfff")))
    if tint_key == "accent":
        from . import palette
        return palette.mix_srgb(p.get("surface_lowest", "#0d0f18"), p.get("primary", "#7aa2f7"), 0.25)
    if tint_key.startswith("#"):
        return tint_key
    return ""


# ------------------------------------------------------------------------------------------- the windows
def window_contract(ss, pals, cfg=None):
    """What KWin's atom_glass effect draws under app windows, per output (connector): the windows' material on
    that screen, how it lies there (veil, grain, composable tint), the palette's colours and the pictures it reads
    (`frost`, `wallpaper`), its parameters, and for one of yours its KWin build (`shader`: the effect compiles it).
    The effect reads it again whenever the file changes.
    pals: {connector: palette}.
      - Blur (`clear`): `mode` -1 and no shader, KWin's blur stays (or composable tint layer if user added one).
      - Clear (`none`, `kind: "transparent"`): `transparent: true`, `mode` -1: atom_glass captures the sharp
        background before KWin blur and blits it back so Clear windows are genuinely transparent with zero blur.
      - Sanded glass (`matte`, `kind: "live"`, `grain: 0.05`): draws the grain shader over KWin's live blur.
      - Liquid glass (`liquid`): `mode` -1 + `liquid: {glass: "glass", ...}` (unified Liquid Glass matching QML).
    `opaque`: the field hides what's behind it (`opaque` and `wallpaper` kinds; false for `live` and `transparent`)."""
    cfg = util.settings() if cfg is None else cfg
    m = main_id(ss)
    infos = material_kit.infos()
    wmod = modifiers("windows", cfg)
    out = {}
    for s in ss:
        p = pals.get(s["name"]) or {}
        mat = of(s["id"], cfg, m)["windows"]
        i = infos.get(mat)
        kind = i.get("kind") if i else ("live" if mat == "liquid" else "opaque")
        look = i.get("windows") if i else None
        transparent = kind == "transparent"
        # Composable local modifier scrim + tint for the windows area
        sc_hex = p.get("surface_lowest", tokens.FALLBACK.get("surface_lowest", "#0d0f18")) if wmod["scrim"] > 0.001 else ""
        tn_hex = _resolve_tint(wmod["tint"], p) if (wmod["tint"] and wmod["tintAlpha"] > 0.001) else ""
        tint_hex, tint_alpha = _combine_tint(sc_hex, wmod["scrim"], tn_hex, wmod["tintAlpha"])
        # A live material with no windows look still needs its shader when a composable tint modifier is active.
        needs_live_tint = (kind == "live" and not look and tint_alpha > 0.001)
        frost = (p.get("_glassFull") or "") if look and i["frost"] else ""
        wall = (p.get("_wallFit") or "") if look and i["wallpaper"] else ""
        legacy_mode = MATERIALS[mat][2] if (look or needs_live_tint) and mat in MATERIALS else None
        o = out[s["name"]] = {
            "material": mat, "mode": legacy_mode if legacy_mode is not None else -1,
            "light": p.get("_scheme") == "light",
            "opaque": kind in ("opaque", "wallpaper"),
            "transparent": transparent,
            "veil": look["veil"] if look else 0.0, "grain": look["grain"] if look else 0.0,
            "picture": frost if legacy_mode == 3 and i and i["frost"] else wall if legacy_mode == 4 and i and i["wallpaper"] else "",
            **{k: p.get(k, tokens.FALLBACK.get(k, "#000000"))
               for k in ("surface_lowest", "surface_high", "primary", "secondary", "tertiary")},
        }
        if tint_hex and tint_alpha > 0.001:
            o["tint"] = tint_hex
            o["tintAlpha"] = tint_alpha
        if look or needs_live_tint:
            if look and i["frost"]:
                o["frost"] = frost
            if look and i["wallpaper"]:
                o["wallpaper"] = wall
            if i and i["params"]:
                o["params"] = material_kit.param_vector(mat, cfg)
            if i and not i.get("builtin"):
                o["shader"] = i["kwin"]
        if mat == "liquid":
            liq = dict(WINDOW_LIQUID)
            if wmod["frost"] > 0.01:
                liq["frost"] = wmod["frost"]
            if tint_hex and tint_alpha > 0.001:
                liq["tint"] = tint_hex
                liq["tintAlpha"] = tint_alpha
            o["liquid"] = liq
    return {"format": WINDOWS_FORMAT, "radius": tokens.TOKENS["radius"]["md"], "fade": kde.wallpaper_fade(),
            "exclude": ["atom-settings", "systemsettings", "org.kde.plasmashell", "plasmashell"], "outputs": out}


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
    return changed
