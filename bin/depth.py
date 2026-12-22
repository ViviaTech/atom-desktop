#!/usr/bin/env python3
"""The desk clock's depth effect, in the background (atom/depth.py says how it works).

    depth.py job         set up if needed, then work through the queue and put the results in the screens'
                         palettes; one job at a time (a second start asks the running one for another round)
    depth.py setup       only the setup: the venv (pinned: atom/data/depth-requirements.txt) and the model
                         (pinned by sha256), with progress in ~/.cache/rice/depth/status.json (the Theme page)
    depth.py status      the state, as JSON
    depth.py remove      delete the venv, the model and every result (frees the disk; the effect stays off)
    depth.py enable|disable|doctor     the native module's hooks (rice.py modules enable|disable depth)
    depth.py compute     (inside the venv) the results for the queued screens
    depth.py preview OUT.png IMG:WxH[@S] ...    (inside the venv) a sheet of results on any wallpapers

The launcher half runs on the system Python with the standard library; the work runs in the venv, which has
onnxruntime. Nothing here waits on the desktop: the palettes change when the results are ready, and the desk
clock moves and fades by itself.
"""
import fcntl
import functools
import hashlib
import json
import os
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


def status(**kv):
    kv.setdefault("at", int(time.time()))
    return depth.set_status(**kv)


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
    lock = open(LOCK, "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        AGAIN.touch()               # (one runs: it takes another round when it's done)
        return 0
    try:
        os.nice(5)
    except OSError:
        pass
    try:
        setup()
    except Exception as e:          # (no network, no disk, a bad download: the clock stays plain)
        util.warn("depth: setup failed: %s", e)
        status(state="error", step="setup", message=_short(e), progress=0)
        return 1
    for _ in range(4):              # (a new wallpaper while it worked: another round)
        AGAIN.unlink(missing_ok=True)
        if not depth.QUEUE.exists():
            break
        status(state="working", step="compute", progress=1, message="Finding the foreground")
        r = subprocess.run([str(PY), "-I", str(Path(__file__).resolve()), "compute"], capture_output=True,
                           text=True, timeout=600)
        if r.returncode:
            util.warn("depth: compute failed: %s", (r.stderr or r.stdout).strip()[-400:])
            status(state="error", step="compute", message=_short((r.stderr or r.stdout).strip().splitlines()[-1:]
                                                                 or "failed"), progress=0)
            return 1
        if not AGAIN.exists():
            break
    status(state="ready", step="", progress=1, message="")
    return 0


def _short(e):
    s = str(e[0] if isinstance(e, list) and e else e)
    return s[:200]


def compute():
    """(in the venv) Every queued screen: its result (cached), then the palettes that still show that wallpaper get the
    result's `_layout` and `_depth`, and the lock screen its own (atom/lock.py)."""
    from atom import lock
    q = util.load_json(depth.QUEUE, {}) or {}
    stamp = depth.QUEUE.stat().st_mtime if depth.QUEUE.exists() else 0
    sess = functools.cache(lambda: depth.session(depth.model_path()))
    results, locked = [], 0
    for s in q.get("screens") or []:
        img = s.get("image")
        if not img or not Path(img).is_file():
            continue
        if s.get("desk", True):
            r = depth.lookup(img, s, force=True)
            if r is None:
                t = time.monotonic()
                r = depth.compute(img, s, sess)
                util.log("depth: %s on %s: %s (%.1f s)", Path(img).name, s["name"],
                         "behind the foreground" if r.get("depth") else "plain clock", time.monotonic() - t)
            results.append((s, r))
        if s.get("lock") and lock.found(img, s) is None:
            t = time.monotonic()
            r = lock.compute(img, s, depth.depth_of(img, s, sess))
            util.log("depth: %s on %s's lock screen: %s (%.1f s)", Path(img).name, s["name"],
                     ", ".join(r["masks"]) + " behind the foreground" if r["masks"] else "nothing to stand behind",
                     time.monotonic() - t)
            locked += 1
    depth.apply(results)
    if locked:
        lock.refresh()
    with util.locked("depth-queue"):
        if depth.QUEUE.exists() and depth.QUEUE.stat().st_mtime == stamp:
            depth.QUEUE.unlink(missing_ok=True)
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
    """Turned off: nothing to stop (the theme run that follows takes the effect out of the palettes)."""
    s = depth.status()
    if s.get("state") in ("setup", "working"):
        status(state="idle", step="", progress=0, message="")
    return 0


def remove():
    for p in (depth.VENV, depth.MODELS):
        shutil.rmtree(p, ignore_errors=True)
    for f in depth.DIR.glob("*"):
        if f.name not in ("job.lock",):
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
    if cmd == "setup":
        try:
            setup()
        except Exception as e:
            status(state="error", step="setup", message=_short(e), progress=0)
            print(f"depth: {e}", file=sys.stderr)
            return 1
        status(state="ready", step="", progress=1, message="")
        return 0
    if cmd == "status":
        print(json.dumps(dict(depth.status(), installed=ready(), enabled=depth.enabled())))
        return 0
    if cmd == "compute":
        return compute()
    if cmd == "preview" and len(argv) > 3:
        print(depth.preview(argv[2], argv[3:], depth.session(depth.model_path())))
        return 0
    if cmd in ("enable", "disable", "doctor", "remove"):
        return {"enable": enable, "disable": disable, "doctor": doctor, "remove": remove}[cmd]()
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
