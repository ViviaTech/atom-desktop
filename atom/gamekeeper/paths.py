"""Paths, state file, log and notifications. GK_HOME / GK_STEAM_ROOT / GK_NO_NOTIFY: the tests' throwaway home."""

import copy
import fcntl
import json
import os
import subprocess
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path

HOME = Path(os.environ.get("GK_HOME") or str(Path.home()))      # (empty = unset)


def _xdg(var, default):
    if os.environ.get("GK_HOME"):
        return HOME / default
    return Path(os.environ.get(var) or HOME / default)


CONFIG_DIR = _xdg("XDG_CONFIG_HOME", ".config") / "atom-plasma"
STATE_DIR = _xdg("XDG_STATE_HOME", ".local/state") / "rice/gamekeeper"
CACHE_DIR = _xdg("XDG_CACHE_HOME", ".cache") / "rice/gamekeeper"
PROFILES = CONFIG_DIR / "gamekeeper.toml"
SETTINGS = CONFIG_DIR / "settings.json"
STATE = STATE_DIR / "state.json"
LOG = STATE_DIR / "gamekeeper.log"
SESSIONS = STATE_DIR / "sessions"
FPS_LOGS = STATE_DIR / "fps"
ENV_FILE = HOME / ".config/environment.d/gaming.conf"
NVIDIA_HOME_CACHE = HOME / ".cache/nvidia"
PACKAGE = Path(__file__).resolve().parent
BIN = PACKAGE.parent.parent / "bin/gamekeeper"     # (the repo's; Steam launch options use ~/.local/bin's link)


def steam_root():
    env = os.environ.get("GK_STEAM_ROOT")
    if env:
        return Path(env)
    for p in (HOME / ".local/share/Steam", HOME / ".steam/steam"):
        if (p / "steamapps").is_dir():
            return p
    return HOME / ".local/share/Steam"


def load_state():
    """The state file. One that can't be read (a power cut) steps aside as state.json.broken: it holds the
    launch options from before Game Keeper."""
    try:
        st = json.loads(STATE.read_text())
        if isinstance(st, dict):
            return st
    except OSError:
        return {}
    except ValueError:
        pass
    try:
        os.replace(STATE, STATE.with_name(STATE.name + ".broken"))
        log(f"{STATE} can't be read: kept as {STATE.name}.broken, starting over")
    except OSError:
        pass
    return {}


def save_state(st):
    write_json(STATE, st)


@contextmanager
def edit_state():
    """Read, change and save the state in one go: a launch, the watcher and the menu can all do so at once."""
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    with open(STATE_DIR / ".state.lock", "w") as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        st = load_state()
        yield st
        write_json(STATE, st)


class LongEdit:
    """The state for a run that takes minutes (a Proton download): `st` is its own copy, and save() writes only
    what the run changed over whatever the file says by then."""

    def __init__(self):
        self.st = load_state()
        self._was = copy.deepcopy(self.st)

    def save(self):
        with edit_state() as now:
            _merge(now, _changes(self._was, self.st))
        self.st.clear()
        self.st.update(now)
        self._was = copy.deepcopy(now)


_GONE = object()


def _changes(was, now):
    """{key: its new value, _GONE, or another such dict}: what turns `was` into `now`."""
    out = {k: _GONE for k in was if k not in now}
    for k, v in now.items():
        if isinstance(v, dict) and isinstance(was.get(k), dict):
            inner = _changes(was[k], v)
            if inner:
                out[k] = _Inner(inner)
        elif k not in was or was[k] != v:
            out[k] = v
    return out


class _Inner(dict):
    """Changes inside a dict (a plain dict in `_changes` is a whole new value)."""


def _merge(into, changes):
    for k, v in changes.items():
        if v is _GONE:
            into.pop(k, None)
        elif isinstance(v, _Inner):
            if not isinstance(into.get(k), dict):
                into[k] = {}
            _merge(into[k], v)
        elif isinstance(v, dict) and isinstance(into.get(k), dict):
            into[k].update(v)               # (both made it meanwhile)
        else:
            into[k] = v


def write_json(path, data):
    write_file(path, json.dumps(data, indent=2, sort_keys=True) + "\n")


def write_file(path, text):
    """The whole new file or the old one, never half; its permissions stay, and a link stays a link."""
    path = Path(os.path.realpath(path))
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(text.encode("utf-8", "surrogateescape"))
            f.flush()
            os.fsync(f.fileno())
        try:
            mode = path.stat().st_mode & 0o7777
        except OSError:
            mode = 0o644
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        Path(tmp).unlink(missing_ok=True)
        raise


def log(msg):
    try:
        LOG.parent.mkdir(parents=True, exist_ok=True)
        if LOG.exists() and LOG.stat().st_size > 1_000_000:
            os.replace(LOG, LOG.with_suffix(".log.1"))
        with LOG.open("a") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + msg + "\n")
    except OSError:
        pass


def notify(title, body, urgency="normal"):
    """Desktop notification; never raises."""
    log(f"notify: {title}: {body}")
    if os.environ.get("GK_NO_NOTIFY"):
        return
    try:
        subprocess.run(
            ["notify-send", "-a", "Game Keeper", "-i", "applications-games",
             "-u", urgency, title, body],
            timeout=10, check=False,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except (OSError, subprocess.SubprocessError):
        pass


@contextmanager
def lock(name="check"):
    """Exclusive non-blocking lock; yields False if another run holds it."""
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    f = open(STATE_DIR / f".{name}.lock", "w")
    try:
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            yield False
            return
        yield True
    finally:
        f.close()


def human_bytes(n):
    n = float(n or 0)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if abs(n) < 1024 or unit == "TB":
            return f"{n:.1f} {unit}" if unit != "B" else f"{int(n)} B"
        n /= 1024
    return f"{n:.1f} TB"
