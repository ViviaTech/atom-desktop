"""What every part of Atom shares: its folders, settings.json, writing files safely, running
commands (failures go to the log), the log itself, template filling and finding font files.

What the user chose (settings.json, saved looks, colours...) is never lost: it's changed under one lock
(edit_settings, hold_lock) and saved with save_choices(), which refuses to write over a file it can't read."""
import contextlib
import functools
import json
import os
import sys
import time
from pathlib import Path

HOME = Path.home()
ROOT = Path(__file__).resolve().parent.parent        # ~/.config/plasma-rice
if ROOT.is_relative_to(HOME.resolve()):              # (a home behind a link, as /home is on Fedora's atomic desktops:
    ROOT = HOME / ROOT.relative_to(HOME.resolve())   #  Atom's folder is under the name everything else goes by)
STATE = HOME / ".local/state/rice"
CACHE = HOME / ".cache/rice"
RUNTIME = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")      # cleared at logout/reboot
LOG_FILE = STATE / "rice.log"


# ---------------------------------------------------------------- settings
CONFIG = HOME / ".config/atom-plasma"
SETTINGS = CONFIG / "settings.json"                     # only what was chosen: atom/options has the rest


def _good():
    return SETTINGS.with_name("settings.last-good.json")


def _written():
    """settings.json as it is. While it can't be read (a slip in a hand edit), the last one that
    could: Atom goes on as it was instead of falling back to the defaults, and says what's wrong."""
    good, why = _good(), unreadable(SETTINGS, dict)
    if why:
        warn("%s can't be read (%s): using the last one that could", SETTINGS, why)
        return load_json(good, {}) or {}
    user = load_json(SETTINGS)
    if user is None:
        return load_json(ROOT / "settings.json", {}) or {}
    try:
        write_if_changed(good, SETTINGS.read_text())
    except OSError:
        pass
    return user


def _today(cfg):
    """What an Atom of before wrote, in today's names (atom/options/format.py)."""
    from .options import format as names
    if not cfg or cfg.get("version", 1) >= names.VERSION:
        return cfg
    return names.settings(cfg, *names.machine())


def settings():
    """What the user chose (~/.config/atom-plasma/settings.json; a settings.json in the repo from before 2026-10-28 counts until
    it's moved), and nothing else: options.get() reads a setting, its default included."""
    return _today(_written())


@contextlib.contextmanager
def edit_settings():
    """The settings, to change: `with util.edit_settings() as cfg: ...`. Read under the lock, as they are at that moment, and
    saved at the end if they changed; an exception saves nothing. (options.put() and change() are for one setting or some.)"""
    import copy
    with locked():
        if why := unreadable(SETTINGS, dict):
            raise Refused(_wont_save(SETTINGS, why))
        written = _written()
        cfg = copy.deepcopy(_today(written))
        yield cfg
        if cfg != written:
            _save_settings(cfg)


def _save_settings(cfg):
    from .options import format as names
    before = load_json(SETTINGS)
    if before and before.get("version", 1) < names.VERSION:        # (the last one an Atom of before could read)
        write_if_changed(SETTINGS.with_name(f"settings.v{before.get('version', 1)}.json"), SETTINGS.read_text())
    save_choices(SETTINGS, {"version": names.VERSION} | cfg)


def wallpaper_dir(cfg=None):
    """The wallpaper collection: the setting wallpaper.folder, else Pictures/Wallpapers (XDG Pictures folder)."""
    from . import options
    d = options.get("wallpaper.folder", cfg=cfg)
    return Path(d).expanduser() if d else _pictures() / "Wallpapers"


@functools.cache
def _pictures():
    import subprocess
    try:
        out = subprocess.run(["xdg-user-dir", "PICTURES"], capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        out = ""
    return Path(out) if out and out != str(HOME) else HOME / "Pictures"


# ---------------------------------------------------------------- files
def script(name, **args):
    """atom/js/<name>.js (a plasmashell or KWin script) with its arguments as `ARGS`, one JSON object."""
    return f"var ARGS = {json.dumps(args)};\n" + (ROOT / "atom/js" / f"{name}.js").read_text()


def load_json(path, default=None):
    try:
        return json.loads(Path(path).read_text())
    except (OSError, ValueError):
        return default


class Refused(Exception):
    """Something wasn't done, to keep what's there; the message says what and why (rice.py prints it and exits 1)."""


def unreadable(path, kind=(dict, list)):
    """Why a JSON file that's there can't be used, "" if it can. Missing or empty is fine: there's nothing in it."""
    try:
        text = Path(path).read_text()
        if text.strip() and not isinstance(json.loads(text), kind):
            return "it isn't the JSON it should be"
    except FileNotFoundError:
        pass
    except (OSError, ValueError) as e:
        return str(e)
    return ""


def _wont_save(path, why):
    path = str(path).replace(str(HOME), "~", 1)
    return f"{path} can't be read ({why}). Nothing was saved over it: fix it, or move it away to start over."


_UMASK = os.umask(0)
os.umask(_UMASK)


def text(path):
    """What a text file holds ("" when it isn't there or can't be read)."""
    try:
        return Path(path).read_text()
    except (OSError, ValueError):
        return ""


def write_if_changed(path, text, sync=False):
    """Write `text` atomically (a file beside it, then a rename), only if the file differs. True if it changed. The
    file keeps its mode, and a link stays a link (dotfile managers) unless it points into Atom's own folder.
    `sync`: on the disk before the old one goes."""
    path = Path(path)
    if path.is_symlink() and not (to := path.resolve()).is_relative_to(ROOT.resolve()):
        path = to
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        if path.read_text() == text:
            return False
    except (OSError, ValueError):
        pass
    try:
        mode = path.stat().st_mode & 0o777
    except OSError:
        mode = 0o666 & ~_UMASK
    import tempfile
    fd, tmp = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=path.parent)
    try:
        with open(fd, "w") as f:
            f.write(text)
            os.fchmod(fd, mode)
            if sync:
                f.flush()
                os.fsync(fd)
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise
    return True


def save_json(path, data, indent=2, sync=False):
    return write_if_changed(path, json.dumps(data, indent=indent, ensure_ascii=False) + "\n", sync)


def save_choices(path, data, indent=2):
    """save_json() for what the user chose: never over a file that's there but can't be read (Refused)."""
    if why := unreadable(path):
        raise Refused(_wont_save(path, why))
    return save_json(path, data, indent, sync=True)


def load_own(path, default):
    """load_json() for what Atom notes for itself and can do without (which monitors it has seen, which bars it made):
    one that can't be read is moved aside as <name>.broken and it starts over."""
    if why := unreadable(path, type(default)):
        warn("%s can't be read (%s): moved to %s.broken, starting over", path, why, Path(path).name)
        os.replace(path, f"{path}.broken")
    return load_json(path, default) or default


def make(out, *cmd, timeout=60):
    """Run a command that writes the file named by its last argument, which is `out` (added here). It's written beside
    `out` and renamed once it's whole, so an interrupted run never leaves half a picture that counts as made."""
    import threading
    out = Path(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_name(f".{os.getpid()}-{threading.get_ident()}-{out.name}")       # (the name's end stays: magick goes by it)
    try:
        done = run(*cmd, str(tmp), timeout=timeout).returncode == 0 and tmp.exists()
        if done:
            tmp.replace(out)
        return done
    finally:
        tmp.unlink(missing_ok=True)


def touch_lru(path):
    """Bump a cached file's atime (leaving mtime untouched so downstream caches keyed on mtime don't
    invalidate) so prune_lru() keeps recently used entries."""
    try:
        st = os.stat(path)
        os.utime(path, ns=(time.time_ns(), st.st_mtime_ns))
    except OSError:
        pass


def prune_lru(folder, keep=32, pattern="*"):
    """Keep the `keep` most recently used non-hidden files matching `pattern` in `folder`."""
    folder = Path(folder)
    if not folder.is_dir():
        return
    files = []
    for f in folder.glob(pattern):
        if f.name.startswith("."):
            continue
        try:
            st = f.stat()
            files.append((max(st.st_atime_ns, st.st_mtime_ns), f))
        except OSError:
            continue
    if len(files) <= keep:
        return
    files.sort(key=lambda pair: pair[0], reverse=True)
    for _, old in files[keep:]:
        old.unlink(missing_ok=True)


_locks = {}
LOCK_WAIT = 120         # seconds for the lock: a few re-themes in a row, not a hung one


def hold_lock(name="rice", wait=LOCK_WAIT):
    """One writer at a time for `name` (~/.local/state/rice/<name>.lock), held until the process ends.
    Taken once per process: a second flock on a new open of the same file would wait for the first. Refused after
    `wait` seconds, naming the process that has it."""
    if name in _locks:
        return
    import fcntl
    STATE.mkdir(parents=True, exist_ok=True)
    f = open(STATE / f"{name}.lock", "a+")
    end = time.monotonic() + wait
    while True:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except BlockingIOError:
            if time.monotonic() > end:
                f.seek(0)
                who = f.read().strip()
                f.close()
                raise Refused(f"another command has been busy for {wait:g} s" + (f" (process {who})" if who else "") + ": try again") from None
            time.sleep(0.05)
    f.seek(0)
    f.truncate()
    f.write(f"{os.getpid()} {' '.join([Path(sys.argv[0] or 'python').name, *sys.argv[1:]])[:120]}")
    f.flush()
    _locks[name] = f


def has_lock(name="rice"):
    return name in _locks


@contextlib.contextmanager
def locked(name="rice"):
    """hold_lock() for a block; a lock this process already had stays its own."""
    had = has_lock(name)
    hold_lock(name)
    try:
        yield
    finally:
        if not had:
            f = _locks.pop(name, None)
            if f:
                f.close()


# ---------------------------------------------------------------- log
@functools.cache
def _logger():
    import logging
    import logging.handlers
    log = logging.getLogger("atom")
    log.setLevel(logging.INFO)
    who = Path(sys.argv[0]).name if sys.argv and sys.argv[0] else "python"
    try:
        if "unittest" not in who:           # (the tests' pretend switches would push the real ones out of it)
            STATE.mkdir(parents=True, exist_ok=True)
            fh = logging.handlers.RotatingFileHandler(LOG_FILE, maxBytes=256 * 1024, backupCount=1)
            fh.setFormatter(logging.Formatter(f"%(asctime)s {who}[{os.getpid()}] %(levelname)s %(message)s", "%Y-%m-%d %H:%M:%S"))
            log.addHandler(fh)
    except OSError:
        pass
    err = logging.StreamHandler(sys.stderr)         # warnings also on stderr: the Customize page shows the last line
    err.setLevel(logging.WARNING)
    err.setFormatter(logging.Formatter(f"{who}: %(message)s"))
    log.addHandler(err)
    return log


def log(msg, *args):
    _logger().info(msg, *args)


def warn(msg, *args):
    _logger().warning(msg, *args)


def run(*cmd, quiet=False, timeout=60):
    """Run a command, capture its output. A failure is logged (unless `quiet`: an answer that may be
    empty on purpose) and never raised: the caller looks at returncode when it matters."""
    import subprocess
    try:
        r = subprocess.run(cmd, check=False, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.SubprocessError) as e:
        if not quiet:
            warn("%s: %s", " ".join(map(str, cmd))[:200], e)
        return subprocess.CompletedProcess(cmd, 127, "", str(e))
    if r.returncode and not quiet:
        warn("%s exited %s: %s", " ".join(map(str, cmd))[:200], r.returncode, (r.stderr or r.stdout).strip()[-400:])
    return r


def run_bytes(cmd, data, timeout=60):
    """A command fed `data` on stdin; its stdout as bytes (b"" if it can't run)."""
    import subprocess
    try:
        return subprocess.run(cmd, input=data, capture_output=True, timeout=timeout).stdout
    except (OSError, subprocess.SubprocessError):
        return b""


def notify(title, body, icon="preferences-desktop-theme", tag="wallpaper"):
    run("notify-send", "-a", "Theme", "-i", str(icon), "-h", f"string:x-canonical-private-synchronous:{tag}", title, body)


def ask(app, title, body, actions, icon, tag, wait):
    """A notification with buttons ({id: its words}): waits for the one picked, "" for none. After `wait` seconds it goes,
    as nobody listens to its buttons any more."""
    import subprocess
    cmd = ["notify-send", "-a", app, "-i", str(icon), "-h", f"string:x-canonical-private-synchronous:{tag}", "--print-id",
           *(f"--action={k}={words}" for k, words in actions.items()), title, body]
    try:
        out = subprocess.run(cmd, capture_output=True, timeout=wait).stdout
        return (out.decode().split() + ["", ""])[1]
    except subprocess.TimeoutExpired as e:
        nid = (e.stdout or b"").split()
        if nid and nid[0].isdigit():
            run("busctl", "--user", "call", "org.freedesktop.Notifications", "/org/freedesktop/Notifications",
                "org.freedesktop.Notifications", "CloseNotification", "u", nid[0].decode(), quiet=True)
    except OSError as e:
        log("notify-send: %s", e)
    return ""


# ---------------------------------------------------------------- templates
_TEMPLATE = None


def fill(text, values, what="template"):
    """{{name}} -> the value (a palette colour as #rrggbb), {{name.rgb}} -> the colour as r;g;b (for ANSI
    escape codes). Names it doesn't know stay as they are, and are logged unless on a comment line
    (# or //), where a template may show the syntax itself."""
    global _TEMPLATE
    if _TEMPLATE is None:
        import re
        _TEMPLATE = re.compile(r"\{\{(\w+)(\.rgb)?\}\}")

    def sub(m):
        v = values.get(m.group(1))
        if v is None:
            return m.group(0)
        if m.group(2):
            from . import palette
            return palette.rgb_csv(v).replace(",", ";")
        return str(v)
    out = _TEMPLATE.sub(sub, text)
    left = {m.group(0) for line in out.splitlines() if not line.lstrip().startswith(("#", "//"))
            for m in _TEMPLATE.finditer(line)}
    if left:
        warn("%s: unknown placeholders %s", what, ", ".join(sorted(left)))
    return out


def __getattr__(name):
    if name in ("logging", "subprocess", "tempfile"):
        import importlib
        mod = importlib.import_module(name)
        globals()[name] = mod
        return mod
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")


# ---------------------------------------------------------------- fonts
@functools.cache
def font(pattern):
    """(file, face index) fontconfig picks for `pattern` (e.g. "Inter:style=Medium"; Inter is one .ttc of
    many faces), so a font package that moves its files doesn't break anything. (None, 0) if none."""
    r = run("fc-match", "-f", "%{file}\n%{index}", pattern, quiet=True)
    f, _, i = r.stdout.partition("\n")
    return (f, int(i or 0)) if f and Path(f).is_file() else (None, 0)
