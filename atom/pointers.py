"""The pointers there are: the cursor themes installed on this machine, each with pictures of its shapes. The pictures are read from
the theme's own files (Xcursor's format) once, into ~/.cache/rice/pointers."""
import collections
import configparser
import functools
import re
import struct
from pathlib import Path

from . import icons, util

PICTURES = util.CACHE / "pointers"
VERSION = 2                     # of the pictures
# what a card shows, each by the names themes know it by
SHAPES = (("arrow", ("default", "left_ptr", "arrow")), ("hand", ("pointer", "pointing_hand", "hand2", "hand1")), ("text", ("text", "xterm", "ibeam")),
          ("busy", ("wait", "watch")), ("grab", ("grab", "openhand", "hand1")), ("resize", ("nwse-resize", "size_fdiag", "bottom_right_corner")))
ALIKE = 9
LARGE = 5                       # times: what the arrow is drawn at, where it's looked at (large())


def _file(folder, names):
    return next((f for n in names if (f := folder / "cursors" / n).is_file()), None)


def image(file):
    """The largest picture in an Xcursor file (its first frame): (its nominal size, width, height, the spot it points with, premultiplied
    BGRA). None: it isn't one."""
    data = Path(file).read_bytes()
    if data[:4] != b"Xcur" or len(data) < 16:
        return None
    head, _, n = struct.unpack_from("<III", data, 4)
    there = [struct.unpack_from("<III", data, head + 12 * i) for i in range(n)]
    pictures = [(size, -at) for kind, size, at in there if kind == 0xfffd0002]
    if not pictures:
        return None
    size, at = max(pictures)
    start, = struct.unpack_from("<I", data, -at)
    w, h, x, y = struct.unpack_from("<IIII", data, 16 - at)
    return size, w, h, (x, y), data[start - at:start - at + w * h * 4]


def large(im):
    """`im` LARGE times as large, its edges as sharp as they were: a flat drawing is drawn again in its own few colours; any other is only
    made larger."""
    from PIL import Image, ImageChops, ImageFilter, ImageStat
    k = LARGE * 2
    up = im.convert("RGBa").resize((im.width * k, im.height * k), Image.Resampling.BICUBIC).convert("RGBA")
    solid = [(n, c[:3]) for n, c in im.getcolors(im.width * im.height) if c[3] > 240]
    many = collections.Counter()
    for n, c in solid:
        many[tuple(v & 0xf8 for v in c)] += n
    main = [c for c, n in many.most_common(6) if n > sum(many.values()) * 0.03]
    plain = up.resize((im.width * LARGE, im.height * LARGE), Image.Resampling.LANCZOS)
    if not main:
        return plain
    inks = Image.new("P", (1, 1))
    inks.putpalette([v for c in main for v in c] + list(main[0]) * (256 - len(main)))
    # (between two colours lies a line of what's neither: the many around it say which it is)
    drawn = up.convert("RGB").quantize(palette=inks, dither=Image.Dither.NONE)
    drawn = Image.frombytes("L", up.size, drawn.tobytes()).filter(ImageFilter.ModeFilter(k - 1))
    flat = Image.frombytes("P", up.size, drawn.tobytes())
    flat.putpalette(inks.getpalette())
    flat = flat.convert("RGB")
    flat.putalpha(up.getchannel("A").point(lambda v: 255 if v > 127 else 0))
    flat = flat.resize(plain.size, Image.Resampling.LANCZOS)
    # (is it still the same picture? One with shades or a soft shadow isn't)
    over = lambda x: Image.alpha_composite(Image.new("RGBA", x.size, "#808080"), x).convert("RGB")
    off = ImageStat.Stat(ImageChops.difference(over(flat.convert("RGBa").resize(im.size, Image.Resampling.BOX).convert("RGBA")), over(im))).mean
    return flat if max(off) < ALIKE else plain


def _pictures(tid, folder):
    """{shape: {file, x, y, w, h}} of a theme: each a picture of what's drawn alone, w x h of the pointer's size large, that points with the
    spot x, y of it; the arrow's also `large`. Made when they aren't there yet."""
    out, kept = {}, PICTURES / f"{tid}.json"
    files = {shape: f for shape, names in SHAPES if (f := _file(folder, names))}
    stamp = [VERSION, *(int(f.stat().st_mtime) for f in files.values())]
    if (had := util.load_json(kept, {})).get("of") == stamp and all(Path(p["file"]).exists() for p in had["pictures"].values()):
        return had["pictures"]
    from PIL import Image
    PICTURES.mkdir(parents=True, exist_ok=True)
    for shape, f in files.items():
        if not (got := image(f)):
            continue
        size, w, h, (x, y), raw = got
        im = Image.frombytes("RGBa", (w, h), raw, "raw", "BGRa").convert("RGBA")
        box = im.getchannel("A").point(lambda v: 255 if v > 24 else 0).getbbox() or (0, 0, w, h)
        im = im.crop(box)
        im.save(PICTURES / f"{tid}-{shape}.png")
        out[shape] = {"file": str(PICTURES / f"{tid}-{shape}.png"), "x": round((x - box[0]) / size, 4), "y": round((y - box[1]) / size, 4), "w": round(im.width / size, 4), "h": round(im.height / size, 4)}
        if shape == "arrow":
            large(im).save(PICTURES / f"{tid}-large.png")
            out[shape]["large"] = str(PICTURES / f"{tid}-large.png")
    util.save_json(kept, {"of": stamp, "pictures": out})
    return out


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
    """[{id, name, pictures: _pictures()}]."""
    out = []
    for tid, (name, folder) in _themes().items():
        try:
            out.append({"id": tid, "name": name, "pictures": _pictures(tid, folder)})
        except (OSError, ValueError, struct.error) as e:
            util.warn("the pointer %s: %s", tid, e)
    return out
