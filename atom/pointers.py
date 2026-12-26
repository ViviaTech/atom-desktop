"""The pointers there are: the cursor themes installed on this machine, each with pictures of its shapes. The pictures are read from
the theme's own files (Xcursor's format) once, into ~/.cache/rice/pointers."""
import configparser
import functools
import re
import struct
from pathlib import Path

from . import icons, util

PICTURES = util.CACHE / "pointers"
# what a card shows, each by the names themes know it by
SHAPES = (("arrow", ("default", "left_ptr", "arrow")), ("hand", ("pointer", "pointing_hand", "hand2", "hand1")), ("text", ("text", "xterm", "ibeam")),
          ("busy", ("wait", "watch")), ("grab", ("grab", "openhand", "hand1")), ("resize", ("nwse-resize", "size_fdiag", "bottom_right_corner")))
PX = 72


def _file(folder, names):
    return next((f for n in names if (f := folder / "cursors" / n).is_file()), None)


def image(file, px=PX):
    """The picture in an Xcursor file nearest to `px` (its first frame), as (width, height, premultiplied BGRA). None: it isn't one."""
    data = Path(file).read_bytes()
    if data[:4] != b"Xcur" or len(data) < 16:
        return None
    head, _, n = struct.unpack_from("<III", data, 4)
    there = [struct.unpack_from("<III", data, head + 12 * i) for i in range(n)]
    pictures = [(size, at) for kind, size, at in there if kind == 0xfffd0002]
    if not pictures:
        return None
    _, at = min(pictures, key=lambda p: (abs(p[0] - px), p[1]))
    start, = struct.unpack_from("<I", data, at)
    w, h = struct.unpack_from("<II", data, at + 16)
    return w, h, data[at + start:at + start + w * h * 4]


def _picture(tid, folder, shape, names):
    """The small picture of a theme's shape, made when it isn't there yet; "" when the theme has none."""
    if not (src := _file(folder, names)):
        return ""
    out = PICTURES / f"{tid}-{shape}-{int(src.stat().st_mtime)}.png"
    if not out.exists():
        from PIL import Image
        got = image(src)
        if not got:
            return ""
        w, h, raw = got
        im = Image.frombytes("RGBa", (w, h), raw, "raw", "BGRa").convert("RGBA")
        PICTURES.mkdir(parents=True, exist_ok=True)
        im.save(out)
    return str(out)


@functools.cache
def names():
    """{theme: its name} of all there are."""
    return {tid: name for tid, (name, _) in _themes().items()}


@functools.cache
def _themes():
    out = {}
    for base in icons.folders():
        for d in sorted(base.iterdir()) if base.is_dir() else ():
            if d.name in out or d.name == "default" or not _file(d, SHAPES[0][1]):
                continue
            ini = configparser.RawConfigParser(strict=False)
            try:
                ini.read_string(util.text(d / "index.theme") if (d / "index.theme").is_file() else "")
                name = ini["Icon Theme"].get("name", d.name).strip('"')
            except (configparser.Error, KeyError):
                name = d.name
            out[d.name] = (name if " " in name else re.sub("[-_]", " ", name), d)
    return dict(sorted(out.items(), key=lambda t: t[1][0].lower()))


def installed():
    """[{id, name, pictures: {shape: file}}]."""
    out = []
    for tid, (name, folder) in _themes().items():
        try:
            out.append({"id": tid, "name": name, "pictures": {s: p for s, n in SHAPES if (p := _picture(tid, folder, s, n))}})
        except (OSError, ValueError, struct.error) as e:
            util.warn("the pointer %s: %s", tid, e)
    return out
