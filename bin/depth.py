#!/usr/bin/env python3
"""The depth effect, in the background (atom/depth.py says how it works).

    depth.py job         set up if needed, then work through the queue and have the desktop and the lock screen
                         laid out again; one job at a time (a second start asks the running one for another round).
                         Without a connection to download with, it stays and goes on once there is one
    depth.py games       depth maps for the launcher's game heroes (only when the runtime and model are already
                         installed; never downloads anything; low priority, one at a time, then rewrites launcher.json)
    depth.py setup       only the setup: the venv (pinned: atom/data/depth-requirements.txt) and the model
                         (pinned by sha256), with progress in ~/.cache/rice/depth/status.json (the Customize page)
    depth.py status      the state, as JSON
    depth.py apart SCREEN    the picture on that screen in its pieces, for the Customize page to show from the side
    depth.py remove      delete the venv, the model and every result (frees the disk; the effect stays off)
    depth.py enable|disable|doctor     the native module's hooks (rice.py modules enable|disable depth)
    depth.py compute     (inside the venv) the queued screens' pictures
    depth.py games-compute  (inside the venv) depth maps for installed games' heroes that lack one

The launcher half runs on the system Python with the standard library; the work runs in the venv, which has
onnxruntime. Nothing here waits on the desktop: what's on it moves and fades by itself when the results are ready.
"""
import fcntl
import functools
import hashlib
import itertools
import json
import os
import re
import shutil
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))                                     # (bin/..: the atom package)
from atom import depth, util  # noqa: E402

PY = depth.VENV / "bin/python"
LOCK = depth.DIR / "job.lock"
AGAIN = depth.DIR / "again"
WAITING = depth.DIR / "waiting.lock"
OFFLINE = 3                                                         # work(): nothing to download with

# how pip and urllib say it, and what the Customize page says of it (the log has the rest)
NO_NET = re.compile(r"name resolution|name or service not known|no address associated|NewConnectionError|unreachable|no route to host|"
                    r"timed out|connection (?:refused|reset|aborted|broke)|remote end closed", re.I)
NO_ROOM = re.compile(r"no space left|disk quota", re.I)
SAYS = {"offline": "There's no connection to download it with. It goes on by itself once you're online.",
        "disk": "There isn't enough room on the disk for it.",
        "setup": "It couldn't be installed. The reason is in Atom's log.",
        "compute": "It couldn't look at the wallpaper. The reason is in Atom's log."}


def status(**kv):
    kv.setdefault("at", int(time.time()))
    return depth.set_status(**dict({"why": ""}, **kv))


def failed(step, e):
    """What stopped it: all of it in the log, words in the status. Returns which words (SAYS)."""
    raw = getattr(e, "stderr", None) or ""
    raw = f"{e} {raw.decode(errors='replace') if isinstance(raw, bytes) else raw}".strip()
    why = step if step == "compute" else "offline" if NO_NET.search(raw) else "disk" if NO_ROOM.search(raw) else "setup"
    util.warn("depth: %s failed: %s", step, raw[-2000:])
    status(state="error", step=step, why=why, message=SAYS[why], progress=0)
    return why


# ---------------------------------------------------------------------------------------------- setup

def venv_want():
    """What the venv must match: its pinned packages and this Python."""
    return hashlib.sha256(depth.REQUIREMENTS.read_bytes() + sys.version.encode()).hexdigest()


def venv_ok():
    marker = depth.VENV / ".atom-depth"
    try:
        return PY.exists() and marker.read_text().strip() == venv_want()
    except OSError:
        return False


def model_ok():
    return depth.model_path().is_file()


def ready():
    return venv_ok() and model_ok()


def build_venv():
    if venv_ok():
        return
    status(state="setup", step="runtime", progress=0.02, message="Installing the runtime")
    util.log("depth: building the venv (atom/data/depth-requirements.txt)")
    if depth.VENV.exists():
        shutil.rmtree(depth.VENV)
    depth.DATA.mkdir(parents=True, exist_ok=True)
    subprocess.run([sys.executable, "-m", "venv", str(depth.VENV)], check=True, capture_output=True)
    pip = [str(PY), "-m", "pip", "--disable-pip-version-check", "-q", "install", "--only-binary", ":all:"]
    subprocess.run(pip + ["-r", str(depth.REQUIREMENTS)], check=True, capture_output=True, timeout=1800)
    (depth.VENV / ".atom-depth").write_text(venv_want() + "\n")
    util.log("depth: venv ready")


def download(url, dest, sha, size):
    """`url` to `dest` through a .part file, checked against `sha` before it's kept; progress in the status."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_name(dest.name + ".part")
    req = urllib.request.Request(url, headers={"User-Agent": "atom-depth"})
    got, last = 0, 0.0
    with urllib.request.urlopen(req, timeout=60) as r, open(tmp, "wb") as f:
        total = int(r.headers.get("Content-Length") or size)
        while block := r.read(1 << 18):
            f.write(block)
            got += len(block)
            if time.monotonic() - last > 0.25:
                last = time.monotonic()
                status(state="setup", step="model", progress=0.3 + 0.7 * got / max(total, 1), done=got,
                       total=total, message="Downloading the depth model")
    if got < total:
        raise ConnectionError(f"{url}: connection broke off at {got} of {total} bytes")
    h = hashlib.sha256()
    with open(tmp, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    if h.hexdigest() != sha:
        tmp.unlink(missing_ok=True)
        raise RuntimeError(f"{url}: checksum mismatch, not used")
    tmp.replace(dest)


def setup():
    """The venv, then the model. Raises on failure (the status says why)."""
    build_venv()
    if not model_ok():
        m = depth.MODEL
        util.log("depth: downloading %s (%s MB)", m["file"], m["size"] >> 20)
        download(m["url"], depth.model_path(), m["sha256"], m["size"])


# ---------------------------------------------------------------------------------------------- the job

def job():
    depth.DIR.mkdir(parents=True, exist_ok=True)
    try:
        os.nice(5)
    except OSError:
        pass
    for nth in itertools.count():
        with open(LOCK, "w") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                AGAIN.touch()       # (one runs: it takes another round when it's done)
                return 0
            code = work()
        if code != OFFLINE or not wait_online(nth):
            return min(code, 1)


def wanted():
    from atom import lock
    from atom.desk import show
    cfg = util.settings()
    return show.wants_depth(cfg) or lock.depth_on(cfg)


def wait_online(nth):
    """Nothing to download with: wait till another try is worth it, True then: when the connection is back, or, where there
    seems to be one and it got nothing, a while later (longer each time: `nth`). False when a job waits already, or nobody
    wants the effect any more. (The job's own lock is free meanwhile: "Try again" doesn't wait for this.)"""
    with open(WAITING, "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return False
        nm = shutil.which("nm-online")
        while wanted():
            began = time.monotonic()
            code = subprocess.run([nm, "-q", "-t", "900"], check=False).returncode if nm else 2    # 0 online, 1 not yet, 2 no idea
            if code != 1:
                back = code == 0 and time.monotonic() - began > 2
                time.sleep(3 if back else min(60 * 2 ** nth, 1800))
                return wanted()
    return False


def work():
    """One go at it, with the job's lock: the setup, then the queue."""
    try:
        setup()
    except Exception as e:          # (no network, no disk, a bad download: the clock stays plain)
        return OFFLINE if failed("setup", e) == "offline" else 1
    for _ in range(4):              # (a new wallpaper while it worked: another round)
        AGAIN.unlink(missing_ok=True)
        if not depth.QUEUE.exists():
            break
        status(state="working", step="compute", progress=1, message="Finding the foreground")
        r = subprocess.run([str(PY), "-I", str(Path(__file__).resolve()), "compute"], capture_output=True,
                           text=True, timeout=600)
        if r.returncode:
            failed("compute", (r.stderr or r.stdout).strip())
            return 1
        if not AGAIN.exists():
            break
    status(state="ready", step="", progress=1, message="")
    return 0


def compute():
    """(in the venv) The picture of every queued screen is read, and what's nearer than anything on its desktop and its lock screen
    stands is made into a mask; then both are laid out again with that. All of it stays on file, so most of the time there's
    little to do."""
    from atom import deskclock, lock
    from atom.desk import show
    q, cfg = util.load_json(depth.QUEUE, {}) or {}, util.settings()
    stamp = depth.QUEUE.stat().st_mtime if depth.QUEUE.exists() else 0
    sess = functools.cache(lambda: depth.session(depth.model_path()))
    for s in q.get("screens") or []:
        img = s.get("image")
        if not img or not Path(img).is_file():
            continue
        t = time.monotonic()
        d = depth.depth_of(img, s, sess)
        desk, at = show.files().get(s["name"]), set()
        if desk and desk["screen"]["image"] == img:
            at |= set(show.planes(desk["screen"], desk["company"], cfg))
        if lock.depth_on(cfg):
            at |= set(lock.planes(img, s, cfg))
        for plane in sorted(at):
            depth.make_near(img, s, plane, d)
        if s.get("apart"):
            depth.make_apart(img, s, d)
        util.log("depth: %s on %s: %s (%.1f s)", Path(img).name, s["name"], f"{len(at)} planes to stand at" if at else "nothing to stand behind",
                 time.monotonic() - t)
    show.again(cfg)
    lock.refresh(cfg)
    if deskclock.last().exists():
        deskclock.refresh(cfg)
    depth.tidy()
    with util.locked("depth-queue"):
        if depth.QUEUE.exists() and depth.QUEUE.stat().st_mtime == stamp:
            depth.QUEUE.unlink(missing_ok=True)
    return 0


class _SessionError(RuntimeError):
    """The depth model itself could not be opened (not a broken input picture)."""


def games():
    """Depth maps for the launcher's game heroes: only when the runtime and model are already installed
    (never downloads anything), low priority, one job at a time."""
    if not depth.installed():
        return 0
    depth.DIR.mkdir(parents=True, exist_ok=True)
    try:
        os.nice(5)
    except OSError:
        pass
    lock_path = depth.DIR / "games.lock"
    again_path = depth.DIR / "games.again"
    with open(lock_path, "a+") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            again_path.touch()      # (one runs: it takes another round when it's done)
            return 0
        py = depth.VENV / "bin/python"
        for _ in range(4):          # (a new or changed hero while it worked: another round)
            again_path.unlink(missing_ok=True)
            if not depth.installed():
                return 0
            r = subprocess.run([str(py), "-I", str(Path(__file__).resolve()), "games-compute"],
                               capture_output=True, text=True)
            if r.returncode:
                raw = (r.stderr or r.stdout).strip()
                util.warn("depth: game-art compute failed: %s", raw[-2000:])
                return 1
            if not again_path.exists():
                break
    return 0


def games_compute(dirs=None, cache=None, db=None, userdata=None, custom=None, art_cache=None):
    """(in the venv) Make missing depth maps for installed games' heroes, then write launcher.json again.
    A broken picture is marked failed for its current version so it never stops the others or retries forever."""
    from atom import home
    if not depth.model_path().is_file():
        return 0
    pending = home.pending_near(dirs=dirs, cache=cache, userdata=userdata, custom=custom, art_cache=art_cache)
    if not pending:
        return 0

    def _open_session():
        try:
            return depth.session(depth.model_path())
        except Exception as e:
            raise _SessionError(e) from e

    sess = functools.cache(_open_session)
    made = 0
    for hero, out_path, fail_path in pending:
        if out_path.is_file() or fail_path.is_file():
            continue
        try:
            st = os.stat(hero)
        except OSError:
            continue
        nkey = home.near_key(hero, st)
        out_path = out_path.with_name(f"{nkey}-near.png")
        fail_path = fail_path.with_name(f"{nkey}-near.failed")
        if out_path.is_file() or fail_path.is_file():
            continue
        t = time.monotonic()
        try:
            depth.make_hero_near(hero, out_path, sess)
        except _SessionError as e:
            util.warn("depth: can't open model %s: %s", depth.model_path(), e)
            if made:
                home.write(trigger=False, dirs=dirs, cache=cache, db=db, userdata=userdata, custom=custom, art_cache=art_cache)
            return 1
        except Exception as e:
            util.warn("depth: hero %s failed: %s", hero, e)
            try:
                util.write_if_changed(fail_path, f"{type(e).__name__}: {e}\n")
            except OSError as we:
                util.warn("depth: can't record failed hero %s: %s", fail_path, we)
            continue
        made += 1
        util.log("depth: hero %s (%.1f s)", Path(hero).name, time.monotonic() - t)
    if made:
        home.write(trigger=False, dirs=dirs, cache=cache, db=db, userdata=userdata, custom=custom, art_cache=art_cache)
    return 0


# ---------------------------------------------------------------------------------------------- hooks

def start_job():
    subprocess.Popen(["nice", "-n", "10", sys.executable, str(Path(__file__).resolve()), "job"],
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True)


def enable():
    """Turned on: set up in the background (the theme run that follows queues the screens)."""
    if not ready():
        status(state="setup", step="runtime", progress=0.01, message="Getting ready")
        start_job()
    return 0


def disable():
    """Turned off: nothing to stop (what stood behind something comes to the front by itself: the setting's own effect)."""
    s = depth.status()
    if s.get("state") in ("setup", "working", "error"):
        status(state="idle", step="", progress=0, message="")
    return 0


def remove():
    for p in (depth.VENV, depth.MODELS):
        shutil.rmtree(p, ignore_errors=True)
    for f in depth.DIR.glob("*"):
        if f.name not in ("job.lock", "games.lock"):
            f.unlink(missing_ok=True)
    status(state="idle", step="", progress=0, message="")
    return 0


def doctor():
    on = depth.enabled()
    checks = []
    if on:
        checks.append({"ok": venv_ok(), "what": "depth effect: its runtime (venv) is installed",
                       "fix": "turn the depth effect off and on again, or run bin/depth.py setup"})
        checks.append({"ok": model_ok(), "what": "depth effect: its model is downloaded",
                       "fix": "bin/depth.py setup (needs the network once)"})
        s = depth.status()
        checks.append({"ok": s.get("state") != "error", "what": "depth effect: the last job worked",
                       "fix": f"{s.get('message') or ''} (log: ~/.local/state/rice/rice.log)".strip()})
    print(json.dumps(checks))
    return 0


def main(argv):
    cmd = argv[1] if len(argv) > 1 else ""
    if cmd == "job":
        return job()
    if cmd == "games":
        return games()
    if cmd == "games-compute":
        return games_compute()
    if cmd == "setup":
        try:
            setup()
        except Exception as e:
            print(f"depth: {SAYS[failed('setup', e)]} ({e})", file=sys.stderr)
            return 1
        status(state="ready", step="", progress=1, message="")
        return 0
    if cmd == "status":
        print(json.dumps(dict(depth.status(), installed=ready(), enabled=depth.enabled())))
        return 0
    if cmd == "apart":
        from atom.desk import show
        return 0 if show.apart(argv[2] if len(argv) > 2 else "") else 1
    if cmd == "compute":
        return compute()
    if cmd in ("enable", "disable", "doctor", "remove"):
        return {"enable": enable, "disable": disable, "doctor": doctor, "remove": remove}[cmd]()
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
