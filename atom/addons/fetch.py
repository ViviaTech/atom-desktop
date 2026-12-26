"""An add-on from wherever it is, as a folder of its own to look at: a folder, an archive (.zip, .tar and its kin), a material in one
.glsl file, or an https link to one of those (or to a repository on GitHub, GitLab or Codeberg).

What comes from elsewhere is only unpacked here, under limits; nothing in it runs. The folders are temporary: store.keep() copies."""
import bz2
import contextlib
import gzip
import http.client
import json
import lzma
import re
import shutil
import tarfile
import tempfile
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

from . import old, store
from .format import FILE, Bad
from .reader import unseen

MOST_BYTES, MOST_FILES = 64 << 20, 2000
PACKED = {b"\x1f\x8b": gzip.open, b"BZh": bz2.open, b"\xfd7zXZ": lzma.open}
REPOSITORIES = {"github.com": "archive/HEAD.tar.gz", "codeberg.org": "archive/HEAD.tar.gz", "gitlab.com": "-/archive/HEAD/addon.tar.gz"}


def _bad(why):
    return Bad([why])


def _copied(f, out, most=None):
    """Copies the open file `f`, up to MOST_BYTES (or `most`)."""
    got, most = 0, most or MOST_BYTES
    while block := f.read(1 << 16):
        got += len(block)
        if got > most:
            raise _bad(f"it's more than {MOST_BYTES >> 20} MB")
        out.write(block)


def _limits(sizes):
    """(One by one: an archive that says it holds terabytes is put down at that file, not read to its end.)"""
    total = 0
    for n, size in enumerate(sizes, 1):
        total += size
        if n > MOST_FILES:
            raise _bad(f"it has more than {MOST_FILES} files")
        if total > MOST_BYTES:
            raise _bad(f"it's more than {MOST_BYTES >> 20} MB")


# ---------------------------------------------------------------- from the network
class _Https(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not newurl.startswith("https://"):
            raise _bad("the link leads to one that isn't https")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def _link(url):
    """What to ask for: a repository's page is its files."""
    u = urllib.parse.urlsplit(url)
    parts = [p for p in u.path.split("/") if p]
    if (tail := REPOSITORIES.get(u.netloc.lower().removeprefix("www."))) and len(parts) == 2:
        return f"https://{u.netloc}/{parts[0]}/{parts[1].removesuffix('.git')}/{tail}"
    return url


def _download(url, to):
    try:
        with urllib.request.build_opener(_Https).open(_link(url), timeout=30) as r, open(to, "wb") as f:
            _copied(r, f)
    except urllib.error.HTTPError as e:
        e.close()
        raise _bad(f"the link answers {e.code} ({e.reason})") from None
    except (urllib.error.URLError, http.client.HTTPException, OSError, ValueError) as e:
        raise _bad(f"the link can't be reached: {getattr(e, 'reason', e)}") from None


# ---------------------------------------------------------------- unpacking
def _unpack(src, to):
    """An archive's files into `to`: plain files and folders, none that would land outside it."""
    to.mkdir()
    try:
        if zipfile.is_zipfile(src):
            with zipfile.ZipFile(src) as z:
                _limits(i.file_size for i in z.infolist())
                for i in [i for i in z.infolist() if not i.is_dir()]:
                    at = (to / i.filename).resolve()
                    if not at.is_relative_to(to.resolve()) or (i.external_attr >> 16) & 0o170000 == 0o120000:
                        raise _bad(f"the archive has a file that points out of it: {i.filename}")
                    at.parent.mkdir(parents=True, exist_ok=True)
                    with z.open(i) as f, open(at, "wb") as out:
                        shutil.copyfileobj(f, out)
                    at.chmod(0o755 if (i.external_attr >> 16) & 0o111 else 0o644)
        else:
            # (what's packed is unpacked under a limit of its own first: a tar's headers can be as large as its files)
            with open(src, "rb") as f:
                head = f.read(8)
            plain = to.with_name("plain.tar")
            with next((o for magic, o in PACKED.items() if head.startswith(magic)), open)(src, "rb") as f, open(plain, "wb") as out:
                _copied(f, out, MOST_BYTES + 2048 * MOST_FILES)
            with tarfile.open(plain, "r:") as t:
                some = []
                _limits(some.append(m) or m.size for m in t)
                if strange := next((m.name for m in some if not m.isreg() and not m.isdir()), None):
                    raise _bad(f"the archive has more than plain files in it: {strange}")
                t.extractall(to, filter="data")
    except (zipfile.BadZipFile, tarfile.TarError, lzma.LZMAError, EOFError, OSError, RuntimeError, NotImplementedError) as e:
        raise _bad(f"it isn't an archive that can be unpacked (.zip, .tar.gz): {e}") from None


def _one_file(src, to):
    """A material in one .glsl file, its addon.json in the comment it starts with."""
    text = src.read_text(errors="replace")
    m = re.match(r"\s*/\*\s*(addon|material)\.json\s*\n(.*?)\*/\s*\n?", text, re.S)
    if not m:
        raise _bad(f"{src.name}: a material in one file starts with its addon.json in a comment: /* addon.json {{ ... }} */")
    to.mkdir()
    (to / f"{m[1]}.json").write_text(m[2])
    (to / "material.glsl").write_text(text[m.end():])


def _root(d):
    """The folder with the add-on in `d`: itself, or the only one in it (as archives have them)."""
    for _ in range(3):
        if (d / FILE).is_file() or old.kind_of(d):
            return d
        some = [x for x in d.iterdir() if x.name[0] != "." and x.name != "__MACOSX"]
        if len(some) != 1 or not some[0].is_dir():
            break
        d = some[0]
    raise _bad(f"there's no {FILE} in it")


def _copy(src, d):
    """The files of the add-on in `src` into `d`: only what's its own (store.files), and nothing from outside."""
    some = store.files(src)
    for f in some:
        name = str(f.relative_to(src))
        if unseen(name):
            raise _bad(f"{name!r}: a file's name has characters in it that can't be seen")
        if f.is_symlink() and not f.resolve().is_relative_to(src.resolve()):
            raise _bad(f"{name} is a link to a file outside its folder")
    _limits(f.stat().st_size for f in some)
    for f in some:
        (d / f.relative_to(src)).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(f, d / f.relative_to(src))


@contextlib.contextmanager
def get(source):
    """(The folder of the add-on at `source`, is it in the format of before) for as long as the block lasts. The folder is a copy
    that can be written to, with just what's kept of it: what's looked at is what's added."""
    with tempfile.TemporaryDirectory(prefix="atom-addon-") as t:
        t, source = Path(t), str(source)
        if source.startswith("http://"):
            raise _bad("a link has to be https")
        if re.match(r"https://", source):
            src = t / (re.sub(r"\W", "", Path(urllib.parse.urlsplit(source).path).stem)[:40] + (".glsl" if source.endswith(".glsl") else ".archive"))
            _download(source, src)
        else:
            src = Path(source.removeprefix("file://")).expanduser()
            if not src.is_dir() and not src.is_file():
                raise _bad(f"there's nothing at {source}")
        d, name = t / "it", src.name.split(".")[0]
        if src.is_file() and src.suffix == ".glsl":
            _one_file(src, d)
        else:
            if not src.is_dir():
                _unpack(src, t / "unpacked")
                src = t / "unpacked"
            src = _root(src)
            name = src.resolve().name if src != t / "unpacked" else name
            try:
                _copy(src, d)
            except OSError as e:
                raise _bad(f"{Path(e.filename or src).name} can't be read: {e.strerror or e}") from None
        before = not (d / FILE).is_file()
        if before:
            try:
                (d / FILE).write_text(json.dumps(old.to_new(d, name), indent=2, ensure_ascii=False) + "\n")
            except ValueError as e:
                raise _bad(str(e)) from None
        yield d, before
