"""A look in a file, to give to somebody (NAME.atomlook): a zip with look.json and, where its owner wanted, the pictures.

look.json: {"atomlook": 1, "name", "look": the saved look (atom/presets.py), "addons": [{id, name}]}. What says who made it is taken out:
the screens go by a number, the pictures by their names, and nothing anybody typed is in it. Add-ons are named, never packed.

A file comes from anywhere: only look.json and pictures are read from it, the pictures are looked at before they're kept, and what
the look says is checked like any setting when it's worn."""
import json
import re
import sys
import zipfile
from pathlib import Path

from . import addons, options, presets, util, walls
from .options import format as names
from .options.kinds import Text

FORMAT = 1
MOST = 60 * 2 ** 20             # bytes a picture can have


def _uses(look):
    """[{id, name}] of the add-ons whose things a look wears."""
    said = set()
    for some in [look.get("set") or {}, *(e.get("set") or {} for e in look["layout"])]:
        for v in some.values():
            said |= {v} if isinstance(v, str) else {re.sub(r"-\d+$", "", x) for x in v if isinstance(x, str)} if isinstance(v, list) else set()
    said |= {(e.get("bar") or {}).get("style") for e in look["layout"]}
    return [{"id": a.id, "name": a.name} for a in addons.every() if not a.own and any(t.key in said for t in a.things)]


def _said(some):
    """The settings of a look without what somebody typed."""
    return {p: v for p, v in (some or {}).items() if (o := options.find(p)) and type(o.kind) is not Text}


def give(name, file, pictures=False):
    """Writes the saved look `name` to `file`. Returns where it is."""
    p = presets.find_preset(presets.presets(), name)
    if not p:
        raise util.Refused(f"there's no saved look called “{name}”")
    number = {e["id"]: str(i + 1) for i, e in enumerate(p["layout"])}
    layout = [{k: e[k] for k in ("x", "y", "w", "h", "main", "colours", "bar") if k in e}
              | {"id": number[e["id"]], "image": Path(e["image"]).name, "set": _said(e.get("set"))} for e in p["layout"] if e.get("image")]
    look = {"name": p["name"], "format": names.LOOKS, "layout": layout, "theme": Path(p.get("theme") or layout[0]["image"]).name,
            "lead": number.get(p.get("lead"), "1"), "set": _said(p.get("set"))}
    out = Path(file).expanduser()
    out = out if out.suffix == ".atomlook" else out.with_name(out.name + ".atomlook")
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_STORED) as z:
        z.writestr("look.json", json.dumps({"atomlook": FORMAT, "name": p["name"], "look": look, "addons": _uses(p)}, ensure_ascii=False, indent=1))
        if pictures:
            for f in {Path(e["image"]) for e in p["layout"] if e.get("image")}:
                if f.is_file():
                    z.write(f, f"pictures/{f.name}")
    return out


def read(file):
    """{name, look, addons, pictures: [names]} of a file; util.Refused when it isn't one."""
    try:
        with zipfile.ZipFile(Path(file).expanduser()) as z:
            if z.getinfo("look.json").file_size > 2 ** 20:
                raise ValueError("too big")
            said = json.loads(z.read("look.json"))
            pictures = [n for n in z.namelist() if re.fullmatch(r"pictures/[^/\\]+", n) and Path(n).suffix.lower() in walls.EXTS]
        look = names.look(said["look"])
        if not isinstance(said["name"], str) or not look["layout"] or not all(isinstance(e.get("image"), str) and isinstance(e.get("id"), str) for e in look["layout"]):
            raise ValueError("nothing in it")
    except (OSError, KeyError, ValueError, TypeError, AttributeError, zipfile.BadZipFile) as e:
        raise util.Refused(f"{Path(file).name} isn't a look: {e}") from e
    mine = {a.id for a in addons.every()}
    uses = [{"id": str(a["id"]), "name": str(a["name"]), "here": a["id"] in mine} for a in said.get("addons") or [] if isinstance(a, dict) and {"id", "name"} <= set(a)]
    return {"name": said["name"][:presets.PRESET_LEN].strip() or "A look", "look": look, "addons": uses, "pictures": [Path(n).name for n in pictures]}


def name(file):
    """What the look in `file` would be called here (another one may have its name already)."""
    want, ps = read(file)["name"], presets.presets()
    n, k = want, 2
    while presets.find_preset(ps, n):
        n, k = f"{want[:presets.PRESET_LEN - 3]} {k}", k + 1
    return n


def _keep(z, entry, folder):
    """The picture `entry` of the zip, in the wallpapers' folder; None when it isn't one."""
    if z.getinfo(entry).file_size > MOST:
        return None
    data, to = z.read(entry), folder / Path(entry).name
    n = 2
    while to.exists() and to.read_bytes() != data:
        to, n = folder / f"{Path(entry).stem}-{n}{Path(entry).suffix}", n + 1
    if not to.exists():
        folder.mkdir(parents=True, exist_ok=True)
        to.write_bytes(data)
        if walls.unusable(to):
            to.unlink()
            return None
    return to


def take(file):
    """The look in `file` among the saved ones (nothing is put on). A picture that isn't in it: this person's own stays. Returns its name."""
    said, called = read(file), name(file)
    now = presets.current_wallpaper()
    here = {}
    with zipfile.ZipFile(Path(file).expanduser()) as z:
        for n in said["pictures"]:
            if f := _keep(z, f"pictures/{n}", walls.WALLDIR):
                here[n] = str(f)
    look = said["look"]
    for e in look["layout"]:
        e["image"] = here.get(Path(e["image"]).name) or now
    look |= {"name": called, "theme": here.get(Path(str(look.get("theme"))).name) or now}
    if not look["theme"]:
        raise util.Refused("choose a wallpaper first: this look brings none")
    ps = presets.presets()
    ps.append(look)
    presets.save_presets(ps)
    return called


def main(args):
    """`atom look give NAME FILE [--pictures]`, `atom look take|show FILE`"""
    words = [a for a in args if not a.startswith("--")]
    if words[0] == "give" and len(words) == 3:
        print(give(words[1], words[2], "--pictures" in args))
    elif words[0] in ("take", "show") and len(words) == 2:
        print(take(words[1]) if words[0] == "take" else json.dumps(read(words[1]), ensure_ascii=False))
    else:
        sys.exit("atom look give NAME FILE [--pictures]\natom look take|show FILE")
