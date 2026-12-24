"""What a bar can hold: the catalog Atom's taskbar editor shows on its Widgets shelf (docs/taskbar/README.md 4.7).

Every Plasma widget installed for this user, the way Plasma's own widget explorer finds them: packages
(`plasma/plasmoids/<id>/metadata.json` in the XDG data dirs) and compiled ones (`plasma/applets/*.so` in Qt's plugin
dirs, their metadata read from the ELF note Qt writes, "qt-project!": a 4-byte header, then CBOR). Plus the bar styles
(built-in `qml/AtomBar/styles/<id>/style.json`, the user's `~/.config/atom-plasma/bar-styles/<id>/style.json`) and the
taskbar materials, so the editor asks once.

Groups: "atom" (Atom's own widgets), "module" (a module's widget: its manifest names it, with the module's on/off),
"button" (one widget, a row per button: atom/buttons.py), "kde" (everything else, third party included). Left out: containments, NoDisplay widgets, KDE's private ones and Atom's
hosts (the bar container, the desk, the shell's host widget).

    rice.py bar catalog [--json]
"""

import json
import locale
import os
import struct
from pathlib import Path

from . import buttons, util

ROOT = Path(__file__).resolve().parent.parent
HOME = Path.home()
STYLES_BUILTIN = ROOT / "qml" / "AtomBar" / "styles"
STYLES_USER = HOME / ".config" / "atom-plasma" / "bar-styles"
# (Atom's hosts, and Panel Colorizer, which Atom's bars don't use)
HIDDEN = {"com.viviatech.bar", "com.viviatech.desk", "com.viviatech.shell", "luisbocanegra.panel.colorizer"}
NOTE = b"qt-project!\x00"


# ---- CBOR (RFC 8949), what Qt's plugin metadata uses ----
class _Break(Exception):
    pass


def _cbor(b, i):
    """One CBOR item of `b` at `i`: (value, next index)."""
    ib = b[i]
    major, info = ib >> 5, ib & 31
    i += 1
    if major == 7:
        if info == 20:
            return False, i
        if info == 21:
            return True, i
        if info in (22, 23):
            return None, i
        if info == 25:
            return _half(struct.unpack(">H", b[i:i + 2])[0]), i + 2
        if info == 26:
            return struct.unpack(">f", b[i:i + 4])[0], i + 4
        if info == 27:
            return struct.unpack(">d", b[i:i + 8])[0], i + 8
        if info == 31:
            raise _Break(i)
        return info, i
    if info < 24:
        n = info
    elif info == 24:
        n, i = b[i], i + 1
    elif info == 25:
        n, i = struct.unpack(">H", b[i:i + 2])[0], i + 2
    elif info == 26:
        n, i = struct.unpack(">I", b[i:i + 4])[0], i + 4
    elif info == 27:
        n, i = struct.unpack(">Q", b[i:i + 8])[0], i + 8
    elif info == 31:
        n = None                    # indefinite length
    else:
        raise ValueError("bad CBOR")
    if major == 0:
        return n, i
    if major == 1:
        return -1 - n, i
    if major in (2, 3):
        if n is None:               # chunks until the break
            out = b""
            while b[i] != 0xFF:
                part, i = _cbor(b, i)
                out += part if isinstance(part, bytes) else part.encode()
            i += 1
            return (out if major == 2 else out.decode("utf-8", "replace")), i
        raw = b[i:i + n]
        return (raw if major == 2 else raw.decode("utf-8", "replace")), i + n
    if major == 4:
        out = []
        while n is None or len(out) < n:
            try:
                v, i = _cbor(b, i)
            except _Break as e:
                return out, e.args[0]
            out.append(v)
        return out, i
    if major == 5:
        out = {}
        while n is None or len(out) < n:
            try:
                k, i = _cbor(b, i)
            except _Break as e:
                return out, e.args[0]
            v, i = _cbor(b, i)
            out[k] = v
        return out, i
    if major == 6:                  # a tag: the item it tags
        return _cbor(b, i)
    raise ValueError("bad CBOR")


def _half(h):
    s, e, f = h >> 15, (h >> 10) & 31, h & 1023
    v = (f / 1024) * 2 ** -14 if e == 0 else float("inf") if e == 31 else (1 + f / 1024) * 2 ** (e - 15)
    return -v if s else v


def plugin_metadata(path):
    """A compiled Qt plugin's JSON metadata (Q_PLUGIN_METADATA FILE), or None."""
    try:
        data = Path(path).read_bytes()
    except OSError:
        return None
    at = data.find(NOTE)
    if at < 0:
        return None
    try:
        top, _ = _cbor(data, at + len(NOTE) + 4)    # (after the header: version, Qt major, minor, arch)
    except (ValueError, IndexError, struct.error):
        return None
    meta = top.get(4) if isinstance(top, dict) else None
    return meta if isinstance(meta, dict) else None


# ---- where Plasma looks ----
def _data_dirs():
    home = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
    rest = [Path(p) for p in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":") if p]
    return [home] + rest


def _plugin_dirs():
    dirs = [Path(p) for p in (os.environ.get("QT_PLUGIN_PATH") or "").split(":") if p]
    dirs += [HOME / ".local/lib/qt6/plugins", Path("/usr/lib/qt6/plugins"), Path("/usr/lib64/qt6/plugins")]
    out = []
    for d in dirs:
        if d not in out:
            out.append(d)
    return out


def _localized(kp, key, langs):
    for lang in langs:
        v = kp.get(f"{key}[{lang}]")
        if v:
            return str(v)
    return str(kp.get(key) or "")


def _langs():
    names = []
    for var in ("LANGUAGE", "LC_ALL", "LC_MESSAGES", "LANG"):
        v = os.environ.get(var)
        if v:
            for part in v.split(":"):
                part = part.split(".")[0]
                if part and part not in ("C", "POSIX"):
                    names += [part, part.split("_")[0]]
            break
    else:
        loc = (locale.getlocale()[0] or "")
        if loc:
            names += [loc, loc.split("_")[0]]
    return [n for i, n in enumerate(names) if n and n not in names[:i]]


def _entry(meta, langs, fallback=""):
    kp = meta.get("KPlugin") or {}
    wid = str(kp.get("Id") or fallback)         # (a compiled plugin's id is its file's name, as KPluginMetaData's)
    if not wid:
        return None
    return {
        "id": wid,
        "name": _localized(kp, "Name", langs) or wid,
        "description": _localized(kp, "Description", langs),
        "icon": str(kp.get("Icon") or "plasma"),
        "symbol": str(meta.get("X-Atom-Symbol") or ""),     # (a glyph of the shell's icon font; else the icon above)
        "category": str(kp.get("Category") or ""),
        "hidden": bool(meta.get("NoDisplay") or kp.get("NoDisplay") or meta.get("X-Plasma-ContainmentType")),
        "tray": bool(meta.get("X-Plasma-NotificationArea") == "true" or meta.get("X-Plasma-NotificationArea") is True),
    }


def installed():
    """Every widget Plasma can add: {id: entry} (packages first: a package wins over a compiled plugin of its id,
    as KPackage's does; the user's data dir before the system's)."""
    langs = _langs()
    found = {}
    for d in _data_dirs():
        root = d / "plasma" / "plasmoids"
        if not root.is_dir():
            continue
        for md in sorted(root.glob("*/metadata.json")):
            meta = util.load_json(md)
            e = _entry(meta, langs, md.parent.name) if isinstance(meta, dict) else None
            if e and e["id"] not in found:
                found[e["id"]] = e
    for d in _plugin_dirs():
        root = d / "plasma" / "applets"
        if not root.is_dir():
            continue
        for so in sorted(root.glob("*.so")):
            meta = plugin_metadata(so)
            e = _entry(meta, langs, so.stem) if meta else None
            if e and e["id"] not in found:
                found[e["id"]] = e
    return found


def _module_widgets():
    """plugin id -> {module, name, icon, enabled} for every module that brings a bar widget."""
    from . import modules
    out = {}
    try:
        mods = modules.discover()
    except Exception:
        return out
    for m in mods:
        if m.get("plasmoid"):
            try:
                on = modules.is_enabled(m["id"])
            except Exception:
                on = True
            out[m["plasmoid"]] = {"module": m["id"], "name": m.get("name") or m["id"], "symbol": m.get("icon") or "",
                                  "enabled": bool(on)}
    return out


def _buttons():
    """The shelf's buttons, in their own order (Atom's, then the modules'): not the ones of a module this machine can't have."""
    from . import modules
    out = []
    cfg = util.settings()
    for b in buttons.every():
        m = modules.get(b["module"]) if b["module"] else None
        on = not m or modules.is_enabled(m["id"], cfg)
        if m and not on and not modules.detected(m):
            continue
        out.append({"id": buttons.named(buttons.WIDGET, b["key"]), "name": b["label"], "description": b["desc"], "icon": "",
                    "symbol": b["icon"], "group": "button", "module": b["module"], "enabled": on or b["toggle"], "tray": False})
    return out


def widgets():
    """The Widgets shelf: [{id, name, description, icon, symbol, group, module, enabled, tray}], by group then name."""
    mods = _module_widgets()
    out = []
    here = installed()
    for wid, e in here.items():
        if e["hidden"] or wid in HIDDEN or ".private." in wid:
            continue
        m = mods.get(wid)
        group = "module" if m else "atom" if wid.startswith("com.viviatech.") else "kde"
        out.append({"id": wid, "name": e["name"], "description": e["description"], "icon": e["icon"],
                    "symbol": m["symbol"] if m else e["symbol"], "group": group, "module": m["module"] if m else "",
                    "enabled": m["enabled"] if m else True, "tray": e["tray"]})
    # modules whose widget isn't installed (off, never set up): still on the shelf, as "off"
    have = {w["id"] for w in out}
    for wid, m in mods.items():
        if wid not in have:
            out.append({"id": wid, "name": m["name"], "description": "", "icon": "", "symbol": m["symbol"],
                        "group": "module", "module": m["module"], "enabled": False, "tray": False})
    order = {"atom": 0, "module": 1, "kde": 3}
    out.sort(key=lambda w: (order[w["group"]], w["name"].casefold()))
    at = sum(1 for w in out if order[w["group"]] < 2)
    return out[:at] + (_buttons() if buttons.WIDGET in here else []) + out[at:]


def styles():
    """[{id, name, description, honours, panel, options, preview, island, layout, layouts, builtin}]: the built-ins, then the user's."""
    out = []
    for root, builtin in ((STYLES_BUILTIN, True), (STYLES_USER, False)):
        if not root.is_dir():
            continue
        for sj in sorted(root.glob("*/style.json"), key=lambda f: (f.parent.name != "islands", f.parent.name)):     # (Atom's own first)
            if not (sj.parent / "Style.qml").is_file():
                continue
            d = util.load_json(sj)
            if not isinstance(d, dict):
                continue
            sid = str(d.get("id") or sj.parent.name)
            if sid != sj.parent.name or any(s["id"] == sid for s in out):
                continue
            out.append({"id": sid, "name": str(d.get("name") or sid), "description": str(d.get("description") or ""),
                        "honours": list(d.get("honours") or []), "panel": d.get("panel") or {},
                        "options": list(d.get("options") or []), "preview": d.get("preview") or {}, "island": list(d.get("island") or []),
                        "layout": str(d.get("layout") or ""), "layouts": list(d.get("layouts") or []), "builtin": builtin})
    return out


def materials():
    """[{id, name}]: the taskbar materials, the built-ins then the user's (atom/materials.py)."""
    from . import materials as mat
    names = {"solid": "Solid", "satin": "Satin", "aurora": "Aurora", "matte": "Sanded glass", "clear": "Blur",
             "liquid": "Liquid glass", "none": "Clear"}
    out = []
    for mid in mat.ids():
        if mid == "noise":
            continue
        info = mat.info(mid) if hasattr(mat, "info") else None
        out.append({"id": mid, "name": names.get(mid) or (info or {}).get("name") or mid.replace("-", " ").title()})
    return out


def sizes():
    """{screen: {now: the bar thickness its size asks for, what a bar's edge catches on when it's dragged; normal: what its
    normal size would}}."""
    from . import panel, screens
    try:
        return {s["name"]: {"now": panel.bar_thickness(s), "normal": panel.BAR_PX * (s.get("comfort") or 1)} for s in screens.screens()}
    except (KeyError, OSError, ValueError) as e:
        util.log(f"bar catalog: no screen sizes: {e}")
        return {}


def catalog():
    from . import bar
    return {"widgets": widgets(), "styles": styles(), "materials": materials(), "sizes": sizes(), "layouts": bar.arrangements()}


def main(args):
    data = catalog()
    if "--json" in args:
        print(json.dumps(data))
        return 0
    for w in data["widgets"]:
        flag = "" if w["enabled"] else "  (off)"
        print(f"{w['group']:<7} {w['id']:<44} {w['name']}{flag}")
    print()
    for s in data["styles"]:
        print(f"style   {s['id']:<44} {s['name']}{'' if s['builtin'] else '  (yours)'}")
    for m in data["materials"]:
        print(f"material {m['id']:<43} {m['name']}")
    return 0
