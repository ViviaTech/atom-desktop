"""Unified tiered module registry for Atom.

Three-tier module model:
  1. Native modules (`tier: "native"`): first-party core desktop capabilities woven into
     Atom Core (gamekeeper, tv_focus, tiling, battery_saver, keyboard_lights,
     boot_theme, login_theme, depth, room), auto-enabled from hardware/software capabilities
     (or, like depth, opt-in: `default_enabled: False`).
  2. Built-in optional modules (`tier: "optional"`): self-contained integrations under
     `<repo>/modules/<id>/module.json`.
  3. User drop-in modules (`tier: "user"`): standalone third-party modules under
     `~/.config/atom-plasma/modules/<id>/module.json`. Off until switched on by hand, whatever their manifest says: until
     then nothing of one is linked, started or loaded. What's Atom's (ids, widgets, QML modules, units) they can't bring.

Every module shares one contract: tri-state `mode` (`auto | on | off`), capabilities (the machine's, which caps.py
probes, and the module's own: `probes`), colours of its own in every palette (`colours`), the packages it needs (`packages`),
declarative config `schema`, `systemd` units (each may need its own capabilities: `unit_needs`
{unit: [capability, ...]}, a unit whose needs this machine lacks is never enabled), lifecycle `setup` hooks (`enable`, `disable`,
`install`, `doctor`), and UI extension metadata (`bar_slot`, `portal_kind`, `desk`, `ui`).
Atom Core never hardcodes or branches on optional module IDs.

A module whose manifest can't be used, and an entry of settings.json `modules` that isn't an object, are left out:
everything else goes on without them, and problems() names them (`rice.py doctor` shows it).
"""
import json
import re
import subprocess
import sys
from pathlib import Path

from . import caps, told, util
from .util import HOME, ROOT

TIERS = ("native", "optional", "user")
EXTERNAL_TIERS = ("optional", "user")
BUILTIN_DIR = ROOT / "modules"
USER_DIR = HOME / ".config/atom-plasma/modules"

# First-party desktop capabilities woven into Core. Keep IDs aligned with settings.json `features.*`
# for seamless backwards compatibility.
NATIVE_MODULES = [
    {
        "id": "tiling",
        "name": "Tiling",
        "subtitle": "Windows arrange themselves side by side (Meta+Alt+T)",
        "icon": "grid_view",
        "bar_slot": "status",
        "order": 10,
        "plasmoid": "com.viviatech.tiling",
        "capabilities": ["krohnkite"],
    },
    {
        "id": "keyboard_lights",
        "name": "Keyboard lights",
        "subtitle": "Your keyboard's lights follow the wallpaper's colours",
        "icon": "keyboard",
        "order": 30,
        "capabilities": [],
        "capabilities_any": ["asus_keyboard", "razer"],
        "capability_missing": "an ASUS or Razer keyboard",
        "systemd": ["atom-plasma-rgb-watch.service"],
        "systemd_inactive": ["atom-plasma-rgb.service"],
    },
    {
        "id": "battery_saver",
        "name": "Battery saver",
        "subtitle": "One switch that makes the battery last longer",
        "icon": "battery_saver",
        "order": 40,
        "capabilities": ["battery"],
        "ui": {"settings_page": "battery"},
    },
    {
        "id": "boot_theme",
        "name": "Boot theme",
        "subtitle": "The start-up menu and splash look like your desktop",
        "icon": "restart_alt",
        "order": 50,
        "capabilities": ["limine", "plymouth"],
    },
    {
        "id": "login_theme",
        "name": "Login theme",
        "subtitle": "The login screen looks like your desktop",
        "icon": "login",
        "order": 60,
        "capabilities": ["plasma_login"],
    },
    {
        "id": "gamekeeper",
        "name": "Game Keeper",
        "subtitle": "Use the desktop with a controller, and Steam games stay tuned",
        "icon": "sports_esports",
        "order": 70,
        "capabilities_any": ["uinput", "steam"],
        "capability_missing": "controller support (uinput) or Steam",
        "systemd": ["atom-plasma-pad.service", "atom-plasma-gamekeeper.timer", "atom-plasma-gamekeeper-steam.path"],
        "systemd_inactive": ["atom-plasma-gamekeeper.service", "atom-plasma-gamekeeper-pending.service"],
        "unit_needs": {"atom-plasma-pad.service": ["uinput"],
                       "atom-plasma-gamekeeper.timer": ["steam"],
                       "atom-plasma-gamekeeper-steam.path": ["steam_user"]},
        "ui": {"settings_page": "pad",
               "bar_buttons": [{"id": "panel", "label": "Game Keeper", "icon": "sports_esports", "panel": "gamekeeper",
                                "desc": "The game you were playing, and what its controller does"}]},
    },
    {
        "id": "tv_focus",
        "name": "TV Focus",
        "subtitle": "Everything moves to the TV, and back when you're done",
        "icon": "tv",
        "order": 80,
        "default_enabled": True,
        "ui": {"bar_buttons": [{"id": "focus", "label": "TV focus", "icon": "tv", "qml": "qml/Atom/buttons/TvFocus.qml",
                                "desc": "Only the TV stays lit"}]},
    },
    {
        # the desk clock's depth effect (atom/depth.py): opt-in, since turning it on downloads a model and its
        # runtime (bin/depth.py builds them in their own venv); the Theme page's Desktop section turns it on
        "id": "depth",
        "name": "Depth effect",
        "subtitle": "The desktop's clock stands behind the wallpaper's scenery",
        "icon": "layers",
        "order": 85,
        "default_enabled": False,
        "desk": True,
        "setup": "bin/depth.py",
        "lifecycle": ["enable", "disable", "doctor"],
    },
    {
        "id": "room",
        "name": "Room",
        "subtitle": "Your room's lights in the Control Center",
        "icon": "light",
        "order": 90,
        "capabilities": ["room_drivers"],
        "capability_missing": "local drivers in ~/.config/atom-plasma/room.json",
        "ui": {"panel_kind": "room", "control_section": "room",
               "bar_buttons": [{"id": "lights", "label": "Room lights", "icon": "lightbulb", "panel": "room",
                                "qml": "qml/Atom/buttons/Room.qml", "desc": "Lit while a light is on; the wheel dims them"}]},
    },
]


# ids a module had before (settings.json may still name them): new id -> old ids
FORMER_IDS = {"gamekeeper": ("gamepad",)}


def _alias_keys(mod_id):
    s = str(mod_id or "").strip().lower()
    if not s:
        return ()
    out = [s]
    for alt in (s.replace("-", "_"), s.replace("_", "-")):
        if alt not in out:
            out.append(alt)
    for new, old in FORMER_IDS.items():
        if s == new:
            out.extend(o for o in old if o not in out)
        elif s in old and new not in out:
            out.append(new)
    return tuple(out)


LISTS = ("capabilities", "capabilities_any", "systemd", "systemd_inactive", "lifecycle", "config")
OBJECTS = ("unit_needs", "ui", "probes", "colours", "packages")


def _check_manifest(raw):
    """Raises ValueError for a field of the wrong kind (its reader would break, or take a word for its letters)."""
    for keys, kind, name in ((LISTS, list, "a list"), (OBJECTS, dict, "an object")):
        for k in keys:
            if raw.get(k) is not None and not isinstance(raw[k], kind):
                raise ValueError(f"\"{k}\" should be {name}")
    for u, needs in (raw.get("unit_needs") or {}).items():
        if not isinstance(needs, list):
            raise ValueError(f"\"unit_needs\" of {u} should be a list")
    for name, probe in (raw.get("probes") or {}).items():
        if not isinstance(probe, dict) or not all(isinstance(probe.get(k, []), list) for k in ("commands", "paths")):
            raise ValueError(f"the probe {name!r} should be {{\"commands\": [...], \"paths\": [...]}}")
    for name, colour in (raw.get("colours") or {}).items():
        if not re.fullmatch(r"#[0-9a-fA-F]{6}", str(colour)):
            raise ValueError(f"the colour {name!r} should be a \"#rrggbb\"")
    for k in ("desk_clock_qml", "top_qml"):
        if not isinstance((raw.get("ui") or {}).get(k, ""), str):
            raise ValueError(f"\"ui.{k}\" should be a path")
    try:
        int(raw.get("order", 100))
    except (TypeError, ValueError):
        raise ValueError("\"order\" should be a number") from None


def within(folder, rel, what):
    """`rel`, a path in a manifest, from the module's folder. Raises ValueError when it leads out of there."""
    p = Path(folder) / rel
    if not p.resolve().is_relative_to(Path(folder).resolve()):
        raise ValueError(f"{what} should be a file in its own folder")
    return p


def _check_paths(raw, mdir):
    ui = raw.get("ui") or {}
    for k in ("desk_clock_qml", "top_qml"):
        within(mdir, ui.get(k) or "", f"\"ui.{k}\"")
    within(mdir, str(raw.get("setup") or "").strip(), "\"setup\"")
    if not re.fullmatch(r"(\w[\w.-]*)?", str(raw.get("plasmoid") or "").strip()):
        raise ValueError("\"plasmoid\" should be a widget's id")


def _check_names(mod):
    """Raises ValueError when a module of the user's brings something under a name of Atom's: it would take its place."""
    ids, widgets, qml, units = {"atom"}, set(), set(), set()
    for m in discover(("native", "optional")):
        ids.update(_alias_keys(m["id"]))
        widgets.add(m["plasmoid"])
        qml.update(Path(q).name for q in m["qml_paths"])
        units.update(m["systemd"] + m["systemd_inactive"] + [Path(u).name for u in m["systemd_paths"]])
    widgets.update(d.name for d in (ROOT / "plasmoids").iterdir())
    qml.update(d.name for d in (ROOT / "qml").iterdir())
    units.update(f.name for f in (ROOT / "systemd").iterdir())
    if mod["id"] in ids:
        raise ValueError(f"the id {mod['id']!r} is Atom's: give it one of its own")
    brings = Path(mod["plasmoid_path"]).is_relative_to(mod["dir"]) if mod["plasmoid_path"] else False
    for taken, names, what in ((widgets, [mod["plasmoid"]] if brings else [], "widget"),
                               (qml, [Path(q).name for q in mod["qml_paths"]], "QML module"),
                               (units, mod["systemd"] + mod["systemd_inactive"] + [Path(u).name for u in mod["systemd_paths"]], "unit")):
        for name in names:
            if name in taken:
                raise ValueError(f"the {what} {name} is Atom's: give it a name of its own")


def _normalize_schema(raw_config):
    schema = []
    for opt in raw_config or []:
        if not isinstance(opt, dict) or not opt.get("key"):
            continue
        entry = {
            "key": str(opt["key"]),
            "label": str(opt.get("label") or opt["key"]),
            "type": str(opt.get("type") or "bool"),
            "default": opt.get("default"),
            "desc": str(opt.get("desc") or ""),
            "look": opt.get("look") is True,        # it changes what you see: the Theme page's; the rest: Atom Settings'
            "section": str(opt.get("section") or ""),
        }
        if entry["type"] == "choice":
            entry["options"] = [
                {"value": str(o["value"]), "label": str(o.get("label") or o["value"]),
                 "dots": list(o.get("dots") or [])}
                for o in (opt.get("options") or []) if isinstance(o, dict) and "value" in o
            ]
        elif entry["type"] in ("int", "number"):
            entry["min"] = opt.get("min", 0)
            entry["max"] = opt.get("max", 100)
            entry["step"] = opt.get("step", 1)
            entry["unit"] = str(opt.get("unit") or "")
        elif entry["type"] == "string":
            entry["placeholder"] = str(opt.get("placeholder") or "")
        schema.append(entry)
    return schema


def _normalize_entry(raw, tier, builtin, mdir):
    """A manifest with its defaults filled in. Raises ValueError when it can't be used."""
    _check_manifest(raw)
    _check_paths(raw, mdir)
    mid = str(raw.get("id") or mdir.name).strip().lower()
    if not mid or not all(c.isalnum() or c in "-_" for c in mid):
        raise ValueError(f"the id {mid!r} should be letters, digits, - and _")
    plasmoid = str(raw.get("plasmoid") or "").strip()
    plasmoid_path = None
    if plasmoid:
        for cand in (mdir / "plasmoid", mdir / plasmoid, ROOT / "plasmoids" / plasmoid):
            if (cand / "metadata.json").is_file():
                plasmoid_path = cand
                break
    systemd_units = [str(u) for u in (raw.get("systemd") or []) if isinstance(u, str) and u.strip()]
    systemd_inactive = [str(u) for u in (raw.get("systemd_inactive") or []) if isinstance(u, str) and u.strip()]
    systemd_paths = []
    qml_paths = []
    if tier != "native":
        if (mdir / "systemd").is_dir():
            systemd_paths = sorted(f for f in (mdir / "systemd").iterdir() if f.suffix in (".service", ".timer"))
        qml_dir = mdir / "qml"
        if qml_dir.is_dir():
            qml_paths = sorted(d for d in qml_dir.iterdir() if d.is_dir() and (d / "qmldir").is_file())
    setup = str(raw.get("setup") or "").strip()
    raw_lc = raw.get("lifecycle")
    if isinstance(raw_lc, list):
        lifecycle = [str(x).strip().lower() for x in raw_lc if isinstance(x, str) and x.strip()]
    elif setup:
        lifecycle = ["enable", "disable"]
    else:
        lifecycle = []
    ui_raw = raw.get("ui")
    ui = {str(k): v for k, v in ui_raw.items()} if isinstance(ui_raw, dict) else {}
    return {
        "id": mid,
        "tier": tier,
        "name": str(raw.get("name") or mid.replace("_", " ").replace("-", " ").title()),
        "subtitle": str(raw.get("subtitle") or ""),
        "icon": str(raw.get("icon") or "extension"),
        "accent": str(raw.get("accent") or ""),
        "bar_slot": str(raw.get("bar_slot") or ""),
        "order": int(raw.get("order", 100)),
        "plasmoid": plasmoid,
        "shortcut": str(raw.get("shortcut") or "") if re.fullmatch(r"Meta\+[A-Z]", str(raw.get("shortcut") or "")) else "",
        "portal_kind": str(raw.get("portal_kind") or ""),
        "desk": bool(raw.get("desk", False)),
        "desk_flag": str(raw.get("desk_flag") or ""),
        "desk_opt": str(raw.get("desk_opt") or ""),
        "capabilities": [str(c) for c in (raw.get("capabilities") or []) if isinstance(c, str)],
        "capabilities_any": [str(c) for c in (raw.get("capabilities_any") or []) if isinstance(c, str)],
        "capability_missing": str(raw.get("capability_missing") or ""),
        "probes": {str(n): {k: [str(v) for v in p.get(k) or []] for k in ("commands", "paths")}
                   for n, p in (raw.get("probes") or {}).items()},
        "colours": {str(n): str(c) for n, c in (raw.get("colours") or {}).items()},
        "default_enabled": raw.get("default_enabled") if isinstance(raw.get("default_enabled"), bool) else None,
        "systemd": systemd_units,
        "systemd_inactive": systemd_inactive,
        "unit_needs": {str(u): [str(c) for c in (n or []) if isinstance(c, str)]
                       for u, n in (raw.get("unit_needs") or {}).items()},
        "setup": setup,
        "lifecycle": lifecycle,
        "ui": ui,
        "schema": _normalize_schema(raw.get("config")),
        "builtin": builtin,
        "dir": str(mdir),
        "plasmoid_path": str(plasmoid_path) if plasmoid_path else "",
        "systemd_paths": [str(p) for p in systemd_paths],
        "qml_paths": [str(p) for p in qml_paths],
    }


def _load_manifest(path, builtin):
    """The module of a module.json. Raises ValueError, saying why, when it can't be used."""
    try:
        raw = json.loads(path.read_text())
    except OSError as e:
        raise ValueError(f"it can't be read: {e.strerror}") from None
    except ValueError as e:
        raise ValueError(f"it isn't JSON: {e}") from None
    if not isinstance(raw, dict):
        raise ValueError("it should be an object")
    raw_tier = str(raw.get("tier") or "").strip().lower()
    if builtin:
        tier = raw_tier if raw_tier in ("native", "optional") else "optional"
    else:
        tier = "user"
    try:
        mod = _normalize_entry(raw, tier=tier, builtin=builtin, mdir=path.parent)
        if not builtin:
            _check_names(mod)
        return mod
    except (TypeError, AttributeError, KeyError, OSError, RuntimeError) as e:       # (whatever _check_manifest doesn't know of)
        raise ValueError(str(e)) from e


def _want_tiers(tiers):
    if tiers is None:
        return set(TIERS)
    if isinstance(tiers, str):
        return {tiers}
    return set(tiers)


def _manifests(root):
    """The module.json files in a modules folder."""
    try:
        return [d / "module.json" for d in sorted(root.iterdir()) if (d / "module.json").is_file()]
    except OSError:
        return []


def discover(tiers=None):
    """All discovered modules across requested tiers (`native`, `optional`, `user`), ordered cleanly. One whose
    manifest can't be used is left out (problems() names it)."""
    want = _want_tiers(tiers)
    by_id = {}
    if "native" in want:
        for raw in NATIVE_MODULES:
            mod = _normalize_entry(raw, tier="native", builtin=True, mdir=ROOT)
            by_id[mod["id"]] = mod
    for root, builtin, default_tier in ((BUILTIN_DIR, True, "optional"), (USER_DIR, False, "user")):
        if default_tier not in want and not (builtin and "native" in want):
            continue
        for mf in _manifests(root):
            try:
                mod = _load_manifest(mf, builtin)
            except ValueError:
                continue
            if mod["tier"] in want:
                by_id[mod["id"]] = mod
    return sorted(by_id.values(), key=lambda m: (0 if m["tier"] == "native" else 1, m["order"], m["id"]))


def problems(cfg=None):
    """What is left out, as [(what is wrong, what to do)]: manifests that can't be used, settings that aren't objects."""
    cfg = util.settings() if cfg is None else cfg
    out = []
    for root, builtin in ((BUILTIN_DIR, True), (USER_DIR, False)):
        for mf in _manifests(root):
            try:
                mod = _load_manifest(mf, builtin)
            except ValueError as e:
                out.append((f"module {mf.parent.name} is left out: {e}", f"put {mf} right, or take its folder away"))
                continue
            from . import buttons                   # (it reads this registry)
            out += [(f"module {mod['id']}: {bad}", f"put its \"bar_buttons\" right in {mf}") for bad in buttons.of(mod)[1]]
    entries = cfg.get("modules")
    if not isinstance(entries or {}, dict):
        entries = {}
        out.append(("\"modules\" in the settings is ignored: it should be an object", f"put it right in {util.SETTINGS}"))
    for mid, entry in (entries or {}).items():
        bad = "" if isinstance(entry, dict) else mid
        if not bad and not isinstance(entry.get("config") or {}, dict):
            bad = f"{mid}.config"
        if bad:
            out.append((f"\"modules.{bad}\" in the settings is ignored: it should be an object",
                        f"atom modules mode {mid} auto|on|off, or put it right in {util.SETTINGS}"))
    return out


def get(mod_id, tiers=None):
    """Find a module by canonical ID or hyphen/underscore alias."""
    aliases = _alias_keys(mod_id)
    if not aliases:
        return None
    mods = discover(tiers=tiers)
    for key in aliases:
        for m in mods:
            if m["id"] == key:
                return m
    return None


def probes():
    """The capabilities modules bring their own probe for: {name: [{"commands": [...], "paths": [...]}, ...]} (two
    modules may need the same program: each says how it's found)."""
    out = {}
    for m in discover():
        for name, probe in m["probes"].items():
            out.setdefault(name, []).append(probe)
    return out


def colours():
    """The colours modules bring, {name: "#rrggbb"}, for the palettes (walls.with_meta), whether the module is on or not:
    switching one on needs no new theme run."""
    return {name: c for m in discover() for name, c in m["colours"].items()}


def detected(mod):
    """Whether this machine appears to have what `mod` needs."""
    needs = mod.get("capabilities") or []
    any_of = mod.get("capabilities_any") or []
    if not needs and not any_of:
        return True
    f = caps.found()
    if not all(f.get(c, False) for c in needs):
        return False
    if any_of and not any(f.get(c, False) for c in any_of):
        return False
    return True


CAP_LABELS = {
    "krohnkite": "Krohnkite",
    "asus_keyboard": "ASUS keyboard",
    "razer": "Razer keyboard",
    "battery": "Battery",
    "limine": "Limine",
    "plymouth": "Plymouth",
    "plasma_login": "Plasma Login Manager",
    "uinput": "controller support (uinput)",
    "steam": "Steam",
    "steam_user": "a Steam login",
    "room_drivers": "a driver for your lights (room.json)",
    "arch": "Arch/CachyOS",
}


def _cap_label(cap):
    """How a capability reads on a page: one a module probes for itself is named by its id."""
    return CAP_LABELS.get(cap) or (cap if " " in cap else cap.replace("_", " ").capitalize())


def missing_capabilities(mod):
    """List of missing capability names (or human hint for `capabilities_any`) for `mod`."""
    f = caps.found()
    missing = [c for c in (mod.get("capabilities") or []) if not f.get(c, False)]
    any_of = mod.get("capabilities_any") or []
    if any_of and not any(f.get(c, False) for c in any_of):
        missing.append(mod.get("capability_missing") or " or ".join(any_of))
    return missing


def found_text(mod):
    """Short human-readable hardware/dependency probe status for UI surfaces (AtomSettings, CLI)."""
    needs = mod.get("capabilities") or []
    any_of = mod.get("capabilities_any") or []
    if not needs and not any_of:
        return "Available"
    f = caps.found()
    if detected(mod):
        present = [_cap_label(c) for c in [*needs, *any_of] if f.get(c, False)]
        return " · ".join(present) if present else "Available"
    miss = missing_capabilities(mod)
    if len(miss) == 1 and miss[0] == "battery":
        return "No battery on this machine"
    if len(miss) == 1 and miss[0] in ("krohnkite", "plasma_login"):
        return f"{CAP_LABELS[miss[0]]} not found"
    pretty = [_cap_label(c) for c in miss]
    return "Needs " + " + ".join(pretty)


def _normalize_mode(val):
    if isinstance(val, bool):
        return "on" if val else "off"
    s = str(val or "").strip().lower()
    if s in ("on", "true", "1"):
        return "on"
    if s in ("off", "false", "0"):
        return "off"
    if s == "auto":
        return "auto"
    return None


def _section(cfg, name):
    """An object in the settings; {} when it isn't there or isn't one."""
    v = cfg.get(name)
    return v if isinstance(v, dict) else {}


def _own_entry(cfg, cid):
    """modules.<id> of the user's settings, to write in: made when it isn't there or isn't an object."""
    cfg["modules"] = _section(cfg, "modules")
    cfg["modules"][cid] = _section(cfg["modules"], cid)
    return cfg["modules"][cid]


def mode(mod_id, cfg=None):
    """Configured mode for `mod_id`: `'auto' | 'on' | 'off'` (`modules.<id>` overrides `features.<id>`)."""
    cfg = util.settings() if cfg is None else cfg
    aliases = _alias_keys(mod_id)
    mods_cfg = _section(cfg, "modules")
    for k in aliases:
        entry = mods_cfg.get(k)
        if isinstance(entry, dict):
            m = _normalize_mode(entry.get("mode"))
            if m is not None:
                return m
            if isinstance(entry.get("enabled"), bool):
                return "on" if entry["enabled"] else "off"
    feats_cfg = _section(cfg, "features")
    for k in aliases:
        if k in feats_cfg:
            m = _normalize_mode(feats_cfg.get(k))
            if m is not None:
                return m
    return "auto"


def auto_on(mod):
    """What `auto` comes to for `mod`: its own default where it has one, else on where this machine has what it needs. One
    of the user's own runs only once it's switched on by hand."""
    if mod["tier"] == "user":
        return False
    own = mod.get("default_enabled")
    return own if isinstance(own, bool) else detected(mod)


def is_enabled(mod_id, cfg=None):
    """Whether module `mod_id` is effectively enabled."""
    cfg = util.settings() if cfg is None else cfg
    mod = get(mod_id)
    cid = mod["id"] if mod else str(mod_id)
    m = mode(cid, cfg)
    if m == "on":
        return True
    if m == "off":
        return False
    return auto_on(mod) if mod else False


def in_place(cfg=None):
    """The modules whose widgets, QML and units are linked where the desktop finds them: Atom's, and the user's that are on."""
    cfg = util.settings() if cfg is None else cfg
    return [m for m in discover() if m["tier"] != "user" or is_enabled(m["id"], cfg)]


def waiting(cfg=None):
    """The user's modules nobody has decided about yet, in words (`atom install` says them)."""
    cfg = util.settings() if cfg is None else cfg
    return [f"your module {m['name']} is off until you switch it on: atom modules enable {m['id']}"
            for m in discover(("user",)) if mode(m["id"], cfg) == "auto"]


def module_config(mod_id, cfg=None):
    """Resolved per-module config dict (manifest defaults overlaid by settings.json modules.<id>.config)."""
    cfg = util.settings() if cfg is None else cfg
    mod = get(mod_id)
    cid = mod["id"] if mod else str(mod_id)
    out = {opt["key"]: opt["default"] for opt in (mod["schema"] if mod else [])}
    mods_cfg = _section(cfg, "modules")
    for k in _alias_keys(cid):
        stored = _section(mods_cfg, k).get("config")
        if isinstance(stored, dict):
            for ck, cv in stored.items():
                out[ck] = cv
            break
    return out


def desk_flags(cfg=None):
    """Map of `{desk_flag: bool}` for every module participating in the desktop layer (`_desk`)."""
    cfg = util.settings() if cfg is None else cfg
    out = {}
    for m in discover():
        if not m["desk"]:
            continue
        flag = m["desk_flag"] or m["id"]
        on = is_enabled(m["id"], cfg)
        if on and m["desk_opt"]:
            on = bool(module_config(m["id"], cfg).get(m["desk_opt"], True))
        out[flag] = on
    return out


def desk_overlays(cfg=None):
    """List of `{"id": mod_id, "qml": abs_path}` for every enabled module declaring `ui.desk_clock_qml`."""
    cfg = util.settings() if cfg is None else cfg
    out = []
    for m in discover():
        rel = (m.get("ui") or {}).get("desk_clock_qml")
        if not rel or not is_enabled(m["id"], cfg):
            continue
        if m["desk_opt"] and not bool(module_config(m["id"], cfg).get(m["desk_opt"], True)):
            continue
        qml_path = (Path(m["dir"]) / rel).resolve()
        if qml_path.is_file():
            out.append({"id": m["id"], "qml": str(qml_path)})
    return out


def top_overlays():
    """List of `{"id", "qml", "default"}` for every module declaring `ui.top_qml`: a component the top strip
    (com.viviatech.glimpse's band, one per screen) lays over its bezel while that module is on (it reads the
    module's live mode through Atom.Prefs, so turning a module on or off needs no palette rewrite; `default` = its
    default_enabled)."""
    out = []
    for m in discover():
        rel = (m.get("ui") or {}).get("top_qml")
        if not rel:
            continue
        qml_path = (Path(m["dir"]) / rel).resolve()
        if qml_path.is_file():
            out.append({"id": m["id"], "qml": str(qml_path), "default": auto_on(m)})
    return out


def control_tiles():
    """List of `{"id", "label", "icon", "offIcon", "onSub", "offSub", "default"}` for every module declaring
    `ui.control_tile`: a quick toggle in the Control Center that switches the whole module on or off (its units
    start and stop with it, so turning one off frees what it holds). The tile reads the live mode through
    Atom.Prefs, so it is listed whether the module is on or off; `default` = its default_enabled."""
    out = []
    for m in discover():
        t = (m.get("ui") or {}).get("control_tile")
        if not isinstance(t, dict):
            continue
        icon = str(t.get("icon") or m.get("icon") or "extension")
        out.append({"id": m["id"], "label": str(t.get("label") or m["name"]), "icon": icon,
                    "offIcon": str(t.get("off_icon") or icon), "onSub": str(t.get("on_sub") or "On"),
                    "offSub": str(t.get("off_sub") or "Off"), "default": auto_on(m)})
    return out


def unit_wanted(mod, unit):
    """Whether this machine has what one of `mod`'s units needs (manifest `unit_needs`)."""
    f = caps.found()
    return all(f.get(c, False) for c in (mod.get("unit_needs") or {}).get(unit, ()))


def module_units(cfg=None):
    """Systemd user units belonging to enabled modules (deduplicated, preserving order; a unit whose
    needs this machine lacks is left out)."""
    cfg = util.settings() if cfg is None else cfg
    out = []
    for m in discover():
        if is_enabled(m["id"], cfg):
            for u in m["systemd"]:
                if u not in out and unit_wanted(m, u):
                    out.append(u)
    return out


def all_module_units():
    """Map of `{unit_name: module_id}` for all units declared by any module."""
    out = {}
    for m in discover():
        for u in m["systemd"] + m["systemd_inactive"]:
            out[u] = m["id"]
    return out


def inactive_units():
    """Set of module-owned unit names that are triggered on demand (timer/udev) rather than kept active."""
    out = set()
    for m in discover():
        out.update(m["systemd_inactive"])
    return out


def state_list(cfg=None, tiers=None):
    """JSON-serializable list of modules with live enabled/mode/detected state and resolved config."""
    cfg = util.settings() if cfg is None else cfg
    out = []
    for m in discover(tiers=tiers):
        out.append({
            "id": m["id"],
            "tier": m["tier"],
            "name": m["name"],
            "subtitle": m["subtitle"],
            "icon": m["icon"],
            "accent": m["accent"],
            "barSlot": m["bar_slot"],
            "order": m["order"],
            "plasmoid": m["plasmoid"],
            "portalKind": m["portal_kind"],
            "desk": m["desk"],
            "ui": m["ui"],
            "builtin": m["builtin"],
            "dir": m["dir"],
            "detected": detected(m),
            "foundText": found_text(m),
            "missing": missing_capabilities(m),
            "mode": mode(m["id"], cfg),
            "enabled": is_enabled(m["id"], cfg),
            "auto": auto_on(m),
            "config": module_config(m["id"], cfg),
            "schema": m["schema"],
        })
    return out


def _coerce_value(opt, raw):
    kind = opt["type"]
    if kind == "bool":
        if isinstance(raw, bool):
            return raw
        s = str(raw).strip().lower()
        if s in ("true", "1", "on", "yes"):
            return True
        if s in ("false", "0", "off", "no"):
            return False
        raise ValueError(f"{opt['key']} takes true or false")
    if kind == "choice":
        allowed = [o["value"] for o in opt.get("options") or []]
        v = str(raw).strip()
        if allowed and v not in allowed:
            raise ValueError(f"{opt['key']} must be one of: {', '.join(allowed)}")
        return v
    if kind == "int":
        v = int(float(raw))
        return max(int(opt.get("min", v)), min(int(opt.get("max", v)), v))
    if kind == "number":
        v = float(raw)
        return max(float(opt.get("min", v)), min(float(opt.get("max", v)), v))
    return str(raw)


class Incomplete(Exception):
    """A module's new mode is saved, but part of it didn't follow: `on` (is it on now) and `failed` (in words)."""

    def __init__(self, on, failed):
        super().__init__("; ".join(failed))
        self.on, self.failed = on, failed


def why(res):
    """The line of a failed command's output that says what went wrong (a compiler's first error, else its last word)."""
    lines = [x.strip() for x in f"{res.stderr or ''}\n{res.stdout or ''}".splitlines() if x.strip()]
    return next((x for x in lines if "error" in x.lower()), lines[-1] if lines else f"exit status {res.returncode}")[:200]


def _run_setup(mod, *args, timeout=20):
    if not mod.get("setup"):
        return None
    script = Path(mod["dir"]) / mod["setup"]
    if not script.is_file():
        return subprocess.CompletedProcess([str(script)], 127, "", f"{script} is missing")
    cmd = (sys.executable, str(script), *args) if script.suffix == ".py" else (str(script), *args)
    return util.run(*cmd, quiet=True, timeout=timeout)


def _parse_json_stdout(res):
    if res is None or res.returncode != 0:
        return None
    text = (res.stdout or "").strip()
    if not text:
        return None
    try:
        return json.loads(text)
    except ValueError:
        return None


def _unit_files(mod):
    """The unit files a module brings: the ones in its own systemd/, a native module's in the repo's."""
    if mod["tier"] != "native":
        return [Path(p) for p in mod["systemd_paths"]]
    return [f for u in mod["systemd"] + mod["systemd_inactive"] if (f := ROOT / "systemd" / u).is_file()]


def _sync_units(mod, on):
    """Start or stop a module's units. Returns what didn't work, in words (a unit this machine lacks the needs of
    (`unit_needs`) isn't wanted, so it's no failure)."""
    # `systemctl disable` on a linked unit removes the link itself, so switching a module back on links
    # its unit files again (as `rice.py install` does), else the enable below would find nothing
    units_dir = HOME / ".config/systemd/user"
    failed = []
    if on:
        relinked = False
        for src in _unit_files(mod):
            dst = units_dir / src.name
            if not dst.exists() and not dst.is_symlink():
                units_dir.mkdir(parents=True, exist_ok=True)
                dst.symlink_to(src)
                relinked = True
        if relinked:
            util.run("systemctl", "--user", "daemon-reload", quiet=True, timeout=15)
    for u in mod["systemd"]:
        want = on and unit_wanted(mod, u)
        if not want and not (units_dir / u).exists():
            continue
        r = util.run("systemctl", "--user", "enable" if want else "disable", "--now", u, quiet=True, timeout=15)
        if r.returncode:
            failed.append(f"{u} didn't {'start' if want else 'stop'}: {why(r)}")
    return failed


def _sync_hooks(mod, on):
    """A module's own enable or disable hook. Returns what didn't work, in words."""
    action = "enable" if on else "disable"
    if not mod.get("setup") or action not in mod.get("lifecycle", ()):
        return []
    r = _run_setup(mod, action)
    return [f"its {action} hook failed: {why(r)}"] if r.returncode else []


def run_install_hooks(plan, cfg=None):
    """Run declared `install` lifecycle hooks for every enabled module; one that fails is a failed step of `plan`.
    Returns `(notes: list[str], rewritten: set[Path])`."""
    cfg = util.settings() if cfg is None else cfg
    notes = []
    rewritten = set()
    for m in discover():
        if not is_enabled(m["id"], cfg) or not m["setup"] or "install" not in m["lifecycle"]:
            continue
        res = _run_setup(m, "install", *(["--dry"] if plan.dry else []))
        data = _parse_json_stdout(res)
        if not isinstance(data, dict):
            plan.fail(f"the install hook of {m['id']}", why(res) if res.returncode else "it doesn't answer with a JSON object",
                      ours=m["tier"] != "user")
            continue
        plan.done += [str(x) for x in (data.get("done") or [])]
        plan.blocked += [str(x) for x in (data.get("blocked") or [])]
        notes += [str(x) for x in (data.get("notes") or [])]
        for p in data.get("rewritten") or []:
            if isinstance(p, str) and p:
                rewritten.add(Path(p))
    return notes, rewritten


def doctor_checks(cfg=None):
    """What is left out (problems()), then the declared `doctor` lifecycle hook of every enabled module.
    Returns `[(ok: bool, what: str, fix: str)]`."""
    cfg = util.settings() if cfg is None else cfg
    out = [(False, what, fix) for what, fix in problems(cfg)] or [(True, "every module and its settings can be read", "")]
    for m in discover():
        if not is_enabled(m["id"], cfg) or not m["setup"] or "doctor" not in m["lifecycle"]:
            continue
        res = _run_setup(m, "doctor")
        data = _parse_json_stdout(res)
        if not isinstance(data, list):
            out.append((False, f"module {m['id']} can't check itself: "
                        + (why(res) if res.returncode else "its doctor hook doesn't answer with a JSON list"),
                        f"look at {Path(m['dir']) / m['setup']}"))
            continue
        for item in data:
            if isinstance(item, dict) and "ok" in item and "what" in item:
                out.append((bool(item["ok"]), str(item["what"]), str(item.get("fix") or "")))
    return out


def refresh_desk(cfg):
    """What the desk's widgets show, from the settings as they are now (into the screens' palettes)."""
    try:
        from . import screens
        p = util.load_json(util.STATE / "palette.json")
        ss = screens.screens(cfg)
        if p and ss:
            screens.apply_screens(ss, cfg, p)
    except Exception as e:
        util.warn("modules: desk refresh skipped: %s", e)


def _ensure_bar_widget(mod, cfg):
    """A module's QML and widget where the desktop finds them and, for a meter, on every bar. Returns what didn't work, in
    words."""
    failed = []
    qml_dest = HOME / ".local/lib/qt6/qml"
    for qp_str in mod.get("qml_paths") or ():
        qp = Path(qp_str)
        link = qml_dest / qp.name
        if not link.exists():
            try:
                link.parent.mkdir(parents=True, exist_ok=True)
                link.symlink_to(qp)
            except OSError as e:
                failed.append(f"its QML isn't linked: {e}")
    if mod["plasmoid_path"]:
        link = HOME / ".local/share/plasma/plasmoids" / mod["plasmoid"]
        if not link.exists():
            try:
                link.parent.mkdir(parents=True, exist_ok=True)
                link.symlink_to(Path(mod["plasmoid_path"]))
            except OSError as e:
                failed.append(f"its widget isn't linked: {e}")
    if not mod["plasmoid"] or mod["bar_slot"] != "meters":
        return failed
    try:
        from . import panel
        if mod["plasmoid"] in panel.sync_meter_modules(cfg):
            failed.append("its widget isn't on every bar")
    except Exception as e:
        failed.append(f"its widget isn't on the bar: {e}")
    return failed


def set_mode(mod_id, raw_mode, apply_live=True):
    """Set `mod_id` to `'auto' | 'on' | 'off'`, persist settings, and sync units/hooks/desk/bar.
    Returns effective enabled bool; Incomplete when a part of it didn't follow (the setting stays as asked)."""
    mod = get(mod_id)
    if not mod:
        raise SystemExit(f"unknown module {mod_id!r}")
    norm = _normalize_mode(raw_mode)
    if norm is None:
        raise SystemExit(f"mode must be auto, on or off (got {raw_mode!r})")
    cid = mod["id"]
    with util.edit_settings() as cfg:
        entry = _own_entry(cfg, cid)
        entry["mode"] = norm
        if norm == "auto":
            entry.pop("enabled", None)
        else:
            entry["enabled"] = (norm == "on")
        if mod["tier"] == "native" or cid in _section(cfg, "features"):
            cfg["features"] = _section(cfg, "features") | {cid: norm}
    full = util.settings()
    on = is_enabled(cid, full)
    if apply_live:
        failed = _sync_units(mod, on) + _sync_hooks(mod, on)
        if on:
            failed += _ensure_bar_widget(mod, full)
        if mod["desk"] or (on and mod["tier"] == "user"):       # (one of yours may be new to the palettes, which list what it brings)
            refresh_desk(full)
        if failed:
            raise Incomplete(on, failed)
    return on


def set_enabled(mod_id, on, apply_live=True):
    """Enable or disable `mod_id`, persist settings, and sync hooks/systemd/desk/bar."""
    return set_mode(mod_id, "on" if on else "off", apply_live=apply_live)


def set_options(mod_id, raw_values, apply_live=True):
    """Set config options of `mod_id`, {key: value}, each validated against its manifest schema (one that isn't right:
    none is set). Returns the values as saved."""
    mod = get(mod_id)
    if not mod:
        raise SystemExit(f"unknown module {mod_id!r}")
    schema = {o["key"]: o for o in mod["schema"]}
    vals = {}
    for key, raw in raw_values.items():
        if key not in schema:
            raise SystemExit(f"module {mod['id']!r} has no option {key!r}")
        try:
            vals[key] = _coerce_value(schema[key], raw)
        except (ValueError, TypeError) as e:
            raise SystemExit(str(e))
    with util.edit_settings() as cfg:
        entry = _own_entry(cfg, mod["id"])
        entry["config"] = _section(entry, "config") | vals
    if apply_live and mod["desk"]:
        refresh_desk(util.settings())
    return vals


def set_option(mod_id, key, raw_value, apply_live=True):
    """Set a single config option on `mod_id` (see set_options)."""
    return set_options(mod_id, {key: raw_value}, apply_live=apply_live)[key]


def _named(mod_id):
    return (get(mod_id) or {"name": mod_id})["name"]


def _switch(mod_id, raw_mode):
    """`modules enable|disable|toggle|mode`: what it came to (told.py). A part that didn't follow is named there, on
    stderr (the Theme page shows its last line) and by the exit status."""
    failed = []
    try:
        on = set_mode(mod_id, raw_mode)
    except Incomplete as e:
        on, failed = e.on, e.failed
    if on:
        try:
            from . import keys
            keys.wake()             # (a key it brought works at once, not from the next login)
        except Exception as e:
            util.warn("modules, %s's key: %s: %s", mod_id, type(e).__name__, e)
    if not (failed and told.in_words()):        # (in words the line below says both)
        told.answer({"id": mod_id, "enabled": on, "mode": mode(mod_id)} | ({"failed": failed} if failed else {}), told.module(_named(mod_id)))
    if failed:
        raise SystemExit(f"{_named(mod_id)} is {'on' if on else 'off'}, but " + "; ".join(failed))


def main(args):
    sub = args[0] if args else "list"
    if sub == "list":
        tiers = None
        if len(args) >= 3 and args[1] == "--tier":
            t = args[2].strip().lower()
            tiers = None if t == "all" else tuple(x.strip() for x in t.split(",") if x.strip())
        told.answer({"dir": str(USER_DIR), "modules": state_list(tiers=tiers)}, told.modules)
    elif sub in ("enable", "disable", "toggle"):
        if len(args) < 2:
            raise SystemExit(f"atom modules {sub} <id>")
        mid = args[1]
        on = True if sub == "enable" else False if sub == "disable" else not is_enabled(mid)
        _switch(mid, "on" if on else "off")
    elif sub == "mode":
        if len(args) < 3:
            raise SystemExit("atom modules mode <id> auto|on|off")
        _switch(args[1], args[2])
    elif sub == "set":
        if len(args) < 4 or len(args) % 2:
            raise SystemExit("atom modules set <id> <key> <value> [<key> <value> ...]")
        vals = set_options(args[1], dict(zip(args[2::2], args[3::2])))
        told.answer({"id": args[1], "values": vals} if len(vals) > 1 else {"id": args[1], "key": args[2], "value": vals[args[2]]},
                    told.options(_named(args[1])))
    else:
        raise SystemExit("atom modules list [--tier native|optional|user|all]|enable|disable|toggle|mode|set ...")
