"""What a command answers: words in a terminal, JSON with --json or into a pipe (Atom's own pages and scripts read that).
Each function turns one command's data into the lines a person reads, in the names the pages use."""
import json
import sys
import time

AS_JSON = False         # (--json was given)


def in_words():
    return not AS_JSON and sys.stdout.isatty()


def answer(data, words):
    print("\n".join(words(data)) if in_words() else json.dumps(data))


def table(rows, gap="  "):
    """Rows of cells as lines, their columns lined up."""
    rows = [[str(c) for c in r] for r in rows]
    wide = [max(len(r[i]) for r in rows if i < len(r)) for i in range(max(map(len, rows), default=0))]
    return [gap.join(c.ljust(wide[i]) if i < len(r) - 1 else c for i, c in enumerate(r)).rstrip() for r in rows]


def ago(at):
    m = int((time.time() - at) / 60)
    return "just now" if m < 1 else f"{m} min ago" if m < 60 else f"{m // 60} h ago" if m < 48 * 60 else f"{m // 1440} days ago"


def _cap(s):
    return s[:1].upper() + s[1:]


# ---- updates
def update(st):
    if st.get("mode") == "none":
        return [_cap(st.get("error") or "this copy can't be updated") + "."]
    have, out = st.get("current") or "no release", st.get("latest")
    lines = [f"Couldn't look for updates: {st['error']}"] if st.get("error") else []
    if st.get("newer"):
        lines.append(f"Atom Desktop {out} is out" + (" (a security fix)" if st.get("critical") else "") + f"; you have {have}.")
        if st.get("summary"):
            lines.append("  " + st["summary"])
        lines.append("Update with: atom update start" if st.get("available") else "This is a developer copy: git pull brings it up to date.")
    elif not lines:
        lines.append(f"You have the newest, {have}, on the {st.get('channel')} channel.")
    install = st.get("install") or {}
    lines += [_cap(str(x)) for x in (st.get("blockers") or []) + (st.get("warnings") or [])]
    if install.get("repo") or install.get("aur"):
        lines.append("Packages Atom would like: " + " ".join(install.get("repo", []) + install.get("aur", [])))
    if st.get("checked"):
        lines.append(f"Looked {ago(st['checked'])}.")
    return lines


def started(what):
    return lambda r: [what if r["started"] else _cap(r["message"]) + "."]


# ---- modules
def modules(d):
    rows = []
    for m in d["modules"]:
        state = "on" if m["enabled"] else "off"
        rows.append([("* " if m["enabled"] else "  ") + m["id"], m["name"], state + ("" if m["mode"] == "auto" else " (set)"),
                     m["subtitle"] + (" · needs " + ", ".join(m["missing"]).replace("_", " ") if m["missing"] else "")])
    return table(rows) + ["", "Switch one with: atom modules enable|disable ID. Your own go in " + d["dir"].replace(str(_home()), "~")]


def _home():
    from .util import HOME
    return HOME


def module(name):
    return lambda r: [f"{name} is {'on' if r['enabled'] else 'off'}" + (", chosen by what this machine has." if r["mode"] == "auto" else ".")]


def options(name):
    return lambda r: [f"{name}: {k} is {v}" for k, v in (r.get("values") or {r.get("key"): r.get("value")}).items()]


# ---- the look
def _x(v):
    return f"{v:g}×"


def sizes(d):
    head = f"Everything at {_x(d['size'])} of what suits each screen." if d["auto"] else f"One size on every screen: {_x(d['size'])}."
    return [head] + table([["  " + s["name"], s["label"], _x(s["size"]) + (" (its own)" if s["own"] else ""), f"what suits it: {_x(s['standard'])}"] for s in d["screens"]])


def screens(ss):
    from . import materials
    return table([[("* " if s["lead"] else "  ") + s["name"], s.get("label") or "", (s["image"] or "no wallpaper").rsplit("/", 1)[-1],
                   ", ".join(dict.fromkeys(materials.name_of(m) for m in materials.of(s["id"]).values()))] for s in ss]) \
        + (["", "* its wallpaper gives the desktop its colours"] if any(s["lead"] for s in ss) else [])


def looks(ps):
    if not ps:
        return ["No saved looks yet. Keep the desktop as it is now with: atom look save NAME"]
    return table([[("* " if p["current"] else "  ") + p["name"], f"{len(p['layout'])} screen" + "s" * (len(p["layout"]) != 1)] for p in ps]) \
        + ["", "Put one on with: atom look load NAME"]


def colours(d):
    out = []
    for s in d if isinstance(d, list) else [d]:
        if not s.get("image"):
            out.append(f"{s['screen']}: no wallpaper")
            continue
        own = set(s["overrides"])
        out.append(f"{s['screen']}: {s['image'].rsplit('/', 1)[-1]}, {s['mood']}" + (" (your pick)" if "mood" in own else ""))
        out += table([["  " + r, s["current"][r] + (" (your pick)" if r in own else "")] for r in s["current"]])
    return out


# ---- the screens
def hdr(d):
    if not d["screens"]:
        return ["No screen that's on can show HDR."]
    return table([[s["connector"], s["label"], "HDR on" if s["hdr"] else "HDR off"] for s in d["screens"]])


def tiling(d):
    if not d.get("available"):
        return ["Tiling needs Krohnkite, a KWin script that isn't installed."]
    return table([[name, "windows side by side" if how == "tile" else "windows float"] for name, how in d.get("screens", {}).items()]) or ["No screens."]
