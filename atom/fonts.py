"""The fonts there are: their names, and adding one from a file."""
import functools
import shutil
from pathlib import Path

from . import util

KINDS = (".ttf", ".otf", ".ttc", ".otc")
FOLDER = util.HOME / ".local/share/fonts"


@functools.cache
def families():
    """Every family installed, by name."""
    said = util.run("fc-list", ":", "family").stdout
    return sorted({line.split(",")[0].strip().replace("\\-", "-") for line in said.splitlines() if line.strip()}, key=str.lower)


@functools.cache
def monos():
    """Those whose letters are all as wide."""
    said = util.run("fc-list", ":spacing=100", "family").stdout
    return sorted({line.split(",")[0].strip().replace("\\-", "-") for line in said.splitlines() if line.strip()}, key=str.lower)


def add(file):
    """Installs the font in `file` for this person. Returns the family's name; util.Refused when it isn't a font."""
    src = Path(file).expanduser()
    if src.suffix.lower() not in KINDS or not src.is_file():
        raise util.Refused(f"{src.name} isn't a font: those end in {', '.join(KINDS)}")
    name = util.run("fc-scan", "--format", "%{family[0]}\n", str(src)).stdout.strip().splitlines()
    if not name:
        raise util.Refused(f"there's no font in {src.name}")
    FOLDER.mkdir(parents=True, exist_ok=True)
    if (to := FOLDER / src.name).resolve() != src.resolve():
        shutil.copyfile(src, to)
    util.run("fc-cache", str(FOLDER), timeout=120)
    families.cache_clear()
    return name[0]
