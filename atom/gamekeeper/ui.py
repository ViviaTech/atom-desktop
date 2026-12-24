"""What Atom's game surfaces show, and the one thing they do here (force quit), as data:

    gamekeeper menu --json [--pid N] [--appid N]   the game menu over a running game (its name, art, how long it has
                                                    run, its Proton, live numbers, Game Keeper's notice for it)
    gamekeeper panel --json                         the side panel outside games (the game to continue, the recent
                                                    ones, Game Keeper's notices)
    gamekeeper kill PID [--dry-run]                 force quit: the game's whole process tree (Steam's reaper and
                                                    what's under it, Wine's server too), as a frozen game needs

Read only, except `kill` and nothing else. Steam's library art and play times are read from its files (the library
cache and the grid folders, localconfig.vdf): the shell never parses them itself."""

import json
import os
import re
import shutil
import signal
import time
from pathlib import Path

from . import options, paths, proton, steam
from .paths import human_bytes as hb

# ---------------------------------------------------------------- Steam's art and play times

ART = {"portrait": ("library_600x900.jpg", "library_capsule.jpg"), "hero": ("library_hero.jpg",),
       "logo": ("logo.png",), "header": ("library_header.jpg", "header.jpg")}
GRID = {"portrait": "p", "hero": "_hero", "logo": "_logo", "header": ""}


def art(appid):
    """A game's art: role -> path. The library cache's, then what the user picked in Steam (its grid folders), which
    wins role by role, as in Steam (the launcher's atom/home.py reads the same places)."""
    root = paths.steam_root()
    out = {}
    cache = root / "appcache/librarycache" / str(appid)
    if cache.is_dir():
        files = {}
        for f in sorted(cache.rglob("*")):
            if f.is_file():
                files.setdefault(f.name, f)
        for role, names in ART.items():
            found = next((files[n] for n in names if n in files), None)
            if found:
                out[role] = str(found)
    try:
        grids = sorted((root / "userdata").glob("*/config/grid"), key=lambda d: d.stat().st_mtime)
    except OSError:
        grids = []
    for d in grids:
        for role, suffix in GRID.items():
            for t in (".png", ".jpg", ".jpeg"):
                if (d / f"{appid}{suffix}{t}").is_file():
                    out[role] = str(d / f"{appid}{suffix}{t}")
                    break
    return out


def played():
    """{appid: {"played": minutes, "lastPlayed": unix}} from Steam's localconfig.vdf (the newest account wins)."""
    out = {}
    try:
        files = sorted((paths.steam_root() / "userdata").glob("*/config/localconfig.vdf"), key=lambda f: f.stat().st_mtime)
    except OSError:
        return out
    for f in files:
        try:
            text = f.read_text(errors="replace")
        except OSError:
            continue
        app = None
        for line in text.splitlines():
            m = re.match(r'\s*"(\d+)"\s*$', line)
            if m:
                app = m.group(1)
                continue
            m = re.match(r'\s*"(Playtime|LastPlayed)"\s*"(\d+)"', line)
            if m and app:
                out.setdefault(app, {})["played" if m.group(1) == "Playtime" else "lastPlayed"] = int(m.group(2))
    return out


# ---------------------------------------------------------------- processes

def _stat(pid):
    """(ppid, start ticks, comm) of a process, or None."""
    try:
        raw = Path(f"/proc/{pid}/stat").read_text()
    except OSError:
        return None
    comm = raw[raw.find("(") + 1:raw.rfind(")")]
    rest = raw[raw.rfind(")") + 2:].split()
    try:
        return int(rest[1]), int(rest[19]), comm
    except (IndexError, ValueError):
        return None


def _cmdline(pid):
    try:
        return [c.decode("utf-8", "replace") for c in Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\0") if c]
    except OSError:
        return []


def _environ(pid):
    try:
        items = Path(f"/proc/{pid}/environ").read_bytes().split(b"\0")
    except OSError:
        return {}
    out = {}
    for it in items:
        k, _, v = it.partition(b"=")
        if k:
            out[k.decode(errors="replace")] = v.decode(errors="replace")
    return out


def _children():
    """ppid -> [pid] for every process."""
    kids = {}
    for d in os.listdir("/proc"):
        if d.isdigit():
            s = _stat(int(d))
            if s:
                kids.setdefault(s[0], []).append(int(d))
    return kids


def tree(root, kids=None):
    """root's descendants (not root), deepest last."""
    kids = _children() if kids is None else kids
    out, todo = [], list(kids.get(root, []))
    while todo:
        p = todo.pop(0)
        out.append(p)
        todo.extend(kids.get(p, []))
    return out


def _started(pid):
    """A process's start, unix time (None when it's gone)."""
    s = _stat(pid)
    if not s:
        return None
    try:
        btime = next(int(line.split()[1]) for line in Path("/proc/stat").read_text().splitlines() if line.startswith("btime"))
    except (OSError, StopIteration, ValueError):
        return None
    return btime + s[1] / os.sysconf("SC_CLK_TCK")


def _reaper_appid(pid):
    """Steam's `reaper SteamLaunch AppId=N` above pid: (appid, reaper pid), or (None, None)."""
    seen = 0
    while pid > 1 and seen < 64:
        seen += 1
        cmd = _cmdline(pid)
        if cmd and (cmd[0].endswith("/reaper") or (_stat(pid) or (0, 0, ""))[2] == "reaper") and "SteamLaunch" in cmd:
            appid = next((c[6:] for c in cmd if c.startswith("AppId=")), None)
            if appid:
                return appid, pid
        s = _stat(pid)
        if not s:
            break
        pid = s[0]
    return None, None


def game_of(pid=None, appid=None):
    """The game a window's process belongs to: {"appid", "root"} (root = the process tree to end: Steam's reaper,
    else the window's own process)."""
    pid = int(pid or 0)
    found, reaper = (None, None)
    if pid > 0:
        found, reaper = _reaper_appid(pid)
        if not found:
            env = _environ(pid)
            found = env.get("SteamAppId") or env.get("SteamGameId") or None
            if found and not found.isdigit():
                found = None
    appid = str(appid or found or "") or None
    if appid and not reaper:
        reaper = steam.running_games().get(appid)
    return {"appid": appid, "root": reaper or (pid if pid > 0 else None)}


# ---------------------------------------------------------------- force quit

# never ended, whatever the tree says (a window's process can be the shell's own, by mistake)
SPARE = {"systemd", "plasmashell", "kwin_wayland", "kwin_x11", "Xwayland", "steam", "steamwebhelper", "ksmserver",
         "kded6", "dbus-daemon", "dbus-broker", "pipewire", "wireplumber", "startplasma-wayland", "sddm", "plasmalogin"}


def kill(pid, dry=False):
    """Force quit the game the window's process `pid` belongs to: everything under Steam's reaper (the reaper goes
    by itself once they're gone: Steam sees the game end), else the process and what it started. SIGKILL: this is
    for a game that froze; Close game asks nicely. Returns the pids ended."""
    pid = int(pid)
    g = game_of(pid)
    root = g["root"] or pid
    kids = _children()
    # (a reaper: what's under it; no reaper: the window's process and what it started)
    targets = tree(root, kids) if root != pid else [pid] + tree(pid, kids)
    mine, me = os.getuid(), os.getpid()
    ancestors, p = set(), me
    while p > 1:
        ancestors.add(p)
        s = _stat(p)
        p = s[0] if s else 1
    out = []
    for t in targets:
        s = _stat(t)
        if not s or t <= 1 or t in ancestors or s[2] in SPARE:
            continue
        try:
            if os.stat(f"/proc/{t}").st_uid != mine:
                continue
        except OSError:
            continue
        out.append(t)
    paths.log(f"kill {pid} ({g['appid'] or 'no appid'}, root {root}): {'would end' if dry else 'ending'} {out}")
    if dry:
        return out
    for t in reversed(out):         # (deepest first: nothing gets a chance to respawn its children)
        try:
            os.kill(t, signal.SIGKILL)
        except OSError:
            pass
    return out


# ---------------------------------------------------------------- notices

def notice_icon(title):
    t = title.lower()
    return ("system_update_alt" if "proton" in t else "developer_board" if "driver" in t
            else "cached" if "cache" in t or "shader" in t else "info")


def _when(s):
    try:
        return time.mktime(time.strptime(s, "%Y-%m-%d %H:%M"))
    except (TypeError, ValueError):
        return 0


def _sessions(appid=None):
    out = []
    for f in paths.SESSIONS.glob("*.json"):
        try:
            m = json.loads(f.read_text())
        except (OSError, ValueError):
            continue
        if appid is None or str(m.get("appid")) == str(appid):
            out.append(m)
    return sorted(out, key=lambda m: m.get("start") or 0)


def tuning(st, appid):
    """How a game starts, for the panel's and Settings' switches: {"tuned": what it is or will be, "soon": it waits for
    Steam to close, "can": Steam knows the game (it keeps launch options only for what ran once), "state": in words}."""
    a = str(appid)
    tuned = steam.launches_tuned(a)
    on, off = a in (st.get("pending_adopt") or {}) and not tuned, a in (st.get("pending_unadopt") or {}) and tuned
    return {"tuned": (tuned or on) and not off, "soon": on or off, "can": bool(steam.get_launch_options(a)),
            "state": "Tuned once Steam closes" if on else "As before once Steam closes" if off else "Tuned" if tuned else "Not tuned"}


UPDATED = re.compile(r"^DW-Proton updated: .*→ (\S+)$")
BROKE = "Steam's shader cache broke"
COMMAND = re.compile(r'\s*Old build kept as "DW-Proton Previous"; undo with: gamekeeper rollback\s*$')    # (kept by older versions)


def _offer(n, st):
    """What a notice offers to do about it: `action` {"do", "label"} for a button, or `done`, what came of it."""
    m = UPDATED.match(n.get("title", ""))
    if m:
        n["body"] = COMMAND.sub("", n.get("body", ""))
        mem = (st.get("proton") or {}).get("DW-Proton") or {}
        if mem.get("skip_tag") == m.group(1):
            n["done"] = "Undone: the build before it is back"
        elif mem.get("installed") == m.group(1) and mem.get("previous"):
            n["action"] = {"do": "rollback", "label": "Undo"}
    elif n.get("title", "").endswith(BROKE) and n.get("appid"):
        n["body"] = "A Steam bug: the game can stutter at every start. With a shader cache of its own it only does the first time."
        t = tuning(st, n["appid"])
        if t["soon"] and t["tuned"]:
            n["done"] = "Fixed once Steam closes"
        elif not t["tuned"]:
            n["action"] = {"do": "tune", "label": "Fix it"}
    return n


def notices(st=None, appid=None):
    """Game Keeper's notices, newest first: what check.py said (kept in the state) and what the state implies (a game
    that keeps its own cache from now on), each with what it offers (_offer). With appid: only the ones about that game
    that still matter, i.e. no session of it has ended since (the first session after a change is the one it's about)."""
    st = paths.load_state() if st is None else st
    out = [_offer(dict(n), st) for n in st.get("notices") or []]
    names = {}
    for a, p in (st.get("private_cache") or {}).items():
        if not steam.launches_tuned(a):
            continue                # (its own cache is Game Keeper's: it starts without)
        out = [n for n in out if not (n.get("appid") == a and n.get("title", "").endswith(BROKE))]      # (that was the fix)
        if not any(n.get("appid") == a and "cache" in n.get("title", "").lower() for n in out):
            names.setdefault(a, steam.app_name(a))
            body = ("Steam's merged cache broke past 4 GiB, so the stutter at the start came back every launch. "
                    "One session compiles; the ones after start warm.") if "4 GiB" in p.get("reason", "") or "Mismatching" in p.get("reason", "") \
                else "One session compiles; the ones after start warm."
            out.append({"when": p.get("since", ""), "appid": a, "icon": "cached",
                        "title": f"{names[a]} keeps its own shader cache now", "short": "This game keeps its own shader cache now",
                        "body": body})
    out.sort(key=lambda n: _when(n.get("when")), reverse=True)
    if appid is None:
        return out
    ended = [s.get("end") or 0 for s in _sessions(appid) if s.get("end")]
    last_end = max(ended) if ended else 0
    return [n for n in out if n.get("appid") == str(appid) and _when(n.get("when")) > last_end]


def remember(st, title, body, appid=None):
    """Keep a notice (check.py's): the side panel and the game menu show them. The newest 12."""
    n = {"when": time.strftime("%Y-%m-%d %H:%M"), "title": title, "body": body, "icon": notice_icon(title)}
    if appid:
        n["appid"] = str(appid)
    keep = [x for x in st.get("notices") or [] if (x.get("title"), x.get("appid")) != (title, n.get("appid"))]
    st["notices"] = ([n] + keep)[:12]


# ---------------------------------------------------------------- the game menu

def _tool_name(versions, tool_path):
    v = (versions or {}).get("proton") or ""
    m = re.match(r"dwproton-(.+)", v)
    if m:
        return f"DW-Proton {m.group(1)}"
    m = re.match(r"proton-(.+)", v, re.I)
    if m:
        return f"Proton {m.group(1)}"
    name = Path(tool_path).name if tool_path else ""
    return f"{name} {v}".strip() if name else v


def _tool_of_tree(root):
    """The Proton build a running game uses, from its processes' command lines."""
    for p in [root] + tree(root):
        for c in _cmdline(p):
            m = re.search(r"(.*/(?:compatibilitytools\.d|steamapps/common)/[^/]*[Pp]roton[^/]*)/", c)
            if m:
                d = Path(m.group(1))
                return _tool_name(proton.tool_versions(d), d)
    return ""


def _mangohud_shown(root):
    """Does the game draw MangoHud's HUD (MANGOHUD=1, not Game Keeper's own see-through fps log)? Then its toggle
    (Shift_R+F12) is a game tool."""
    for p in [root] + tree(root)[:40]:
        env = _environ(p)
        if env.get("MANGOHUD") == "1" and str(paths.CACHE_DIR / "mangohud") not in env.get("MANGOHUD_CONFIGFILE", ""):
            return True
    return False


def _fps_now(appid):
    """The game's fps over its last two seconds, from the MangoHud log Game Keeper keeps (opt-in: fps_log)."""
    d = paths.FPS_LOGS / str(appid)
    try:
        logs = [p for p in d.glob("*.csv") if not p.name.endswith("_summary.csv")]
    except OSError:
        return None
    if not logs:
        return None
    f = max(logs, key=lambda p: p.stat().st_mtime)
    if time.time() - f.stat().st_mtime > 10:
        return None
    try:
        with f.open("rb") as fh:
            fh.seek(max(0, f.stat().st_size - 4096))
            lines = fh.read().decode(errors="replace").splitlines()[1:]
    except OSError:
        return None
    vals = []
    for line in lines[-10:]:
        try:
            vals.append(float(line.split(",")[0]))
        except (ValueError, IndexError):
            pass
    return round(sum(vals) / len(vals)) if vals else None


def _gpu():
    try:
        from .sampler import Nvml
        g = Nvml().read()
    except Exception:
        return {}
    return {"gpuTemp": g.get("gpu_temp"), "vramMiB": g.get("vram_mib"), "vramTotalMiB": g.get("vram_total_mib")}


def _compiling(session):
    """Is the driver compiling shaders right now (the session's last sample grew the cache)?"""
    if not session or session.get("end"):
        return None
    csv_f = Path(session.get("session", "")).with_suffix(".csv")
    try:
        with csv_f.open("rb") as fh:
            fh.seek(max(0, csv_f.stat().st_size - 512))
            last = fh.read().decode(errors="replace").strip().splitlines()[-1].split(",")
        if time.time() - float(last[0]) > 15:
            return None
        return int(float(last[-1] or 0)) >= 256
    except (OSError, ValueError, IndexError):
        return None


def menu(pid=None, appid=None):
    """The game menu's data for the game a window belongs to."""
    g = game_of(pid, appid)
    a = g["appid"]
    st = paths.load_state()
    data = {"appid": a, "name": "", "art": {}, "since": None, "tool": "", "live": {}, "notice": None,
            "keeper": False, "cache": "", "tools": {"gsr": bool(shutil.which("gsr-ui")), "mangohud": False}}
    session = None
    if a:
        data["name"] = steam.app_name(a)
        if data["name"] == f"app {a}":
            data["name"] = ""
        data["art"] = art(a)
        running = [s for s in _sessions(a) if not s.get("end")]
        session = running[-1] if running else None
        if session and g["root"] and session.get("start") and (_started(g["root"]) or 0) > session["start"] + 30:
            session = None          # (a session file left behind by a crash: not this run)
        data["keeper"] = steam.launches_tuned(a)
        if a in (st.get("private_cache") or {}):
            data["cache"] = "Own shader cache"
    if session:
        data["since"] = session.get("start")
        data["tool"] = _tool_name(session.get("versions"), session.get("tool"))
    if not data["since"] and g["root"]:
        data["since"] = _started(g["root"])
    if not data["tool"] and g["root"]:
        data["tool"] = _tool_of_tree(g["root"])
    if g["root"]:
        data["tools"]["mangohud"] = _mangohud_shown(g["root"])
    live = _gpu()
    if a and options.load()["fps_log"]:
        live["fps"] = _fps_now(a)
    live["compiling"] = _compiling(session)
    data["live"] = {k: v for k, v in live.items() if v is not None}
    if a:
        ns = notices(st, a)
        if ns:
            n = ns[0]
            data["notice"] = {"icon": n.get("icon") or "info", "title": n.get("short") or n["title"], "body": n.get("body", "")}
    return data


# ---------------------------------------------------------------- the side panel

def _ago(ts):
    if not ts:
        return ""
    t = time.localtime(ts)
    days = (time.mktime(time.localtime()[:3] + (0, 0, 0, 0, 0, -1)) - time.mktime(t[:3] + (0, 0, 0, 0, 0, -1))) / 86400
    if days < 1:
        return "Today"
    if days < 2:
        return "Yesterday"
    return time.strftime("%-d %b", t)


TOOLS = {"228980"}          # (Steamworks Common Redistributables and the like: not games)


def by_last_played(apps, times=None, first=()):
    """The installed games' ids, the ones played last first (`first` before them all), without Proton and the like."""
    times = played() if times is None else times
    return sorted((a for a in apps if a not in TOOLS and not apps[a]["name"].lower().startswith(("proton", "steam linux runtime", "steamworks"))),
                  key=lambda a: (a in first, (times.get(a) or {}).get("lastPlayed", 0)), reverse=True)


def panel(limit=5):
    """The side panel's data: installed Steam games by when they were last played (the first is the one to continue),
    Game Keeper's state for each, the running ones, and the notices."""
    st = paths.load_state()
    apps = steam.installed_apps()
    times = played()
    running = steam.running_games()
    private = st.get("private_cache") or {}
    merged = steam.merged_caches()
    recent = by_last_played(apps, times, running)[:limit]
    games = []
    for a in recent:
        t = times.get(a) or {}
        done = [s for s in _sessions(a) if s.get("summary")]
        last = done[-1] if done else None
        how = tuning(st, a)
        tag = "own cache" if a in private and how["tuned"] and not how["soon"] else ""
        if a in merged and merged[a] >= steam.GIB4 and not tag:
            tag = f"Steam's cache {hb(merged[a])}"
        summary = ""
        if last:
            s = last["summary"]
            bits = [f"{round(s['minutes'] / 60, 1):g} h" if s.get("minutes", 0) >= 60 else f"{round(s.get('minutes') or 0)} min"]
            fps = (s.get("fps") or {}).get("avg")
            if fps:
                bits.append(f"{round(fps)} fps")
            summary = " · ".join(bits)
        games.append({"appid": a, "name": apps[a]["name"], "art": art(a), "lastPlayed": t.get("lastPlayed", 0),
                      "when": "Playing now" if a in running else _ago(t.get("lastPlayed")), "played": t.get("played", 0),
                      **how, "tag": tag, "running": a in running, "last": summary})
    return {"games": games, "notices": [{k: n.get(k, "") for k in ("icon", "title", "body", "when", "appid", "action", "done")}
                                          for n in notices(st)[:4]],
            "steam": paths.steam_root().joinpath("steamapps").is_dir()}
