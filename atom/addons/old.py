"""What people made before there was one format (2.0 alphas): a module's module.json, a material's material.json, a taskbar style's
style.json, a focus ring's selector.json, a lock screen face's face.json. to_new() says the same in an addon.json, so a folder of
any of them can still be added (store.py)."""
import json
from pathlib import Path

FILES = ("module.json", "material.json", "style.json", "selector.json", "face.json")
PARTS = {"selector.json": "Motion.qml", "face.json": "Face.qml"}


def kind_of(folder):
    """Which of the old formats `folder` is in; "" for none."""
    d = Path(folder)
    if name := next((n for n in FILES if (d / n).is_file()), ""):
        return name
    return next((n for n, main in (("style.json", "Style.qml"), *PARTS.items()) if (d / main).is_file()), "")      # (their file was optional)


def _option(o):
    kinds = {"bool": "switch", "enum": "choice", "int": "number", "string": "text"}
    t = str(o.get("type") or ("number" if "min" in o else "bool"))
    out = {"id": o.get("key") or o.get("id"), "type": kinds.get(t, t), "name": o.get("label") or o.get("name") or o.get("key"), "line": o.get("desc"),
           "default": o.get("default"), "group": o.get("section"), "hint": o.get("placeholder"), "look": o.get("look"), "hidden": o.get("hidden")}
    if out["type"] == "choice":
        of = [x if isinstance(x, dict) else {"value": x} for x in o.get("options") or o.get("values") or []]
        out["of"] = {str(x.get("value")): str(x.get("label") or x.get("value")).capitalize() if "label" not in x else str(x["label"]) for x in of}
        out["dots"] = {str(x["value"]): x["dots"] for x in of if x.get("dots")}
    if out["type"] == "number":
        out |= {k: o.get(k, d) for k, d in (("min", 0), ("max", 100 if "key" in o else 1), ("step", 1 if "key" in o else None), ("unit", None))}
    return _said(out)


def _said(d):
    return {k: v for k, v in d.items() if v is not None and (k == "default" or v is not False and v not in ("", [], {}))}


def _module(m, mid):
    ui = m.get("ui") or {}
    probes = m.get("probes") or {}
    need = lambda c: {"id": c, "name": c.replace("_", " ").capitalize()} | {k: v for k, v in probes[c].items() if v} if c in probes else c
    needs = [need(c) for c in m.get("capabilities") or []]
    if m.get("capabilities_any"):
        needs.append([need(c) for c in m["capabilities_any"]])
    has = lambda kind, tid, **more: things.append(_said({"kind": kind, "id": tid} | more))
    things = []
    if m.get("plasmoid"):
        has("bar", mid, widget=m["plasmoid"], slot=m.get("bar_slot") if m.get("bar_slot") in ("meters", "status") else None)
    if m.get("portal_kind"):
        has("panel", m["portal_kind"], keys=m.get("shortcut"))
    for b in ui.get("bar_buttons") or []:
        has("button", b.get("id"), name=b.get("label"), line=b.get("desc"), icon=b.get("icon"), panel=b.get("panel"), run=b.get("run"), toggle=b.get("toggle"), file=b.get("qml"))
    if t := ui.get("control_tile"):
        has("switch", mid, name=t.get("label"), icon=t.get("icon"), off_icon=t.get("off_icon"), says=_said({"on": t.get("on_sub"), "off": t.get("off_sub")}))
    if ui.get("top_qml"):
        has("strip", mid, file=ui["top_qml"])
    if ui.get("desk_clock_qml"):
        has("figure", mid, file=ui["desk_clock_qml"], when=m.get("desk_opt"))
    if m.get("systemd") or m.get("systemd_inactive"):
        has("service", mid, units=m.get("systemd"), starts=m.get("systemd_inactive"))
    out = {"name": m.get("name") or mid.replace("_", " ").replace("-", " ").title(), "line": m.get("subtitle"), "icon": m.get("icon"), "accent": m.get("accent"),
           "needs": needs, "colours": m.get("colours"), "setup": m.get("setup"), "hooks": m.get("lifecycle"),
           "options": [_option(o) for o in m.get("config") or [] if isinstance(o, dict)]}
    return out, things


def to_new(folder, name=""):
    """The addon.json of a folder in one of the old formats, as an object. `name`: what the folder was called, where this is a copy.
    ValueError when there's nothing to go by."""
    d = Path(folder)
    was = kind_of(d)
    try:
        m = json.loads((d / was).read_text()) if (d / was).is_file() else {}
    except (OSError, ValueError) as e:
        raise ValueError(f"{was} can't be read: {e}") from None
    if not was or not isinstance(m, dict):
        raise ValueError("it has no addon.json")
    mid = str(m.get("id") or name or d.name).strip().lower()
    try:
        if was == "module.json":
            out, things = _module(m, mid)
        else:
            out = {"name": m.get("name") or mid.replace("-", " ").capitalize(), "line": m.get("description"), "by": m.get("author")}
            t = {"id": mid}
            if was == "material.json":
                t |= {"kind": "material", "ground": m.get("kind"), "options": [_option(p) for p in m.get("params") or []]}
                t |= {k: m[k] for k in ("inputs", "grain", "veilScale", "surfaces", "windows") if k in m}
            elif was == "style.json":
                t |= {"kind": "style", "window": m.get("panel"), "options": [_option(o) for o in m.get("options") or []], "each": [_option(o) for o in m.get("island") or []]}
                t |= {k: m.get(k) for k in ("honours", "preview", "layout")}
                t["layouts"] = [_said({"id": x.get("id"), "name": x.get("name"), "line": x.get("description"), "zones": x.get("zones")}) for x in m.get("layouts") or []]
            else:
                t |= {"kind": "ring" if was == "selector.json" else "face", "depth": m.get("depth")}
            things = [{k: v for k, v in _said(t).items()} | ({"windows": False} if m.get("windows") is False else {})]
    except (TypeError, AttributeError, KeyError) as e:
        raise ValueError(f"{was} can't be read: {e}") from None
    return {"format": 1, "id": mid} | _said(out) | {"version": "1.0", "atom": "2.0", "brings": things}
