"""Command line."""

import argparse
import re
import shlex
import sys
import time
from pathlib import Path

from . import __version__, check, launch, paths, profiles, proton, report, sampler, steam, ui

BIN = str(paths.HOME / ".local/bin/gamekeeper")
ENV_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")


def split_launch_options(lo):
    """'A=1 game-performance %command% -x' -> ({'A': '1'}, True, ['%command%', '-x'])."""
    tokens = shlex.split(lo or "")
    env = {}
    while tokens and ENV_RE.match(tokens[0]):
        k, v = tokens.pop(0).split("=", 1)
        env[k] = v
    perf = bool(tokens) and Path(tokens[0]).name == "game-performance"
    if perf:
        tokens.pop(0)
    if "%command%" not in tokens:
        tokens = ["%command%"] + tokens  # bare options are game arguments
    return env, perf, tokens


def adopt(appid, dry=False):
    los = steam.get_launch_options(appid)
    if not los:
        raise SystemExit(f"app {appid} has no entry in Steam's localconfig.vdf (launch it once first)")
    cur = next(iter(los.values())) or ""
    if "gamekeeper" in cur:
        print(f"already adopted: {cur}")
        if not dry and (paths.load_state().get("pending_adopt") or {}).get(str(appid)):
            with paths.edit_state() as st:
                st["pending_adopt"].pop(str(appid), None)
        return 0
    env, perf, rest = split_launch_options(cur)
    data = profiles.load()
    g = profiles.game(data, appid)
    name = steam.app_name(appid)
    if g is None:
        if not dry:
            profiles.append_game_section(appid, name, env)
        keep = {}
    else:  # env the profile doesn't already carry stays in the launch options
        keep = {k: v for k, v in env.items() if (g.get("env") or {}).get(k) != v}
    prefix = " ".join(f"{k}={shlex.quote(v)}" for k, v in keep.items())
    new = " ".join(p for p in (prefix, BIN, "run", shlex.join(rest)) if p)
    print(f"{name} ({appid})\n  was: {cur or '(empty)'}\n  now: {new}")
    if not perf:
        print("  note: game-performance was not in use; the profile's `performance` option decides now")
    if dry:
        return 0
    if steam.steam_running():
        with paths.edit_state() as st:
            st.setdefault("pending_adopt", {})[str(appid)] = time.strftime("%Y-%m-%d %H:%M")
        print("  Steam is running (it rewrites localconfig.vdf when it exits), so this is queued:\n"
              "  it is applied automatically right after Steam closes.")
        return 0
    with paths.edit_state() as st:      # (the way back first)
        st.setdefault("adopted", {})[str(appid)] = {"original": cur, "new": new,
                                                    "when": time.strftime("%Y-%m-%d %H:%M")}
    try:
        steam.set_launch_options(appid, new)
    except BaseException:
        with paths.edit_state() as st:
            (st.get("adopted") or {}).pop(str(appid), None)
        raise
    with paths.edit_state() as st:
        (st.get("pending_adopt") or {}).pop(str(appid), None)
    return 0


def apply_pending(wait=0):
    """Apply what was queued while Steam was running, games handed over and given back (path unit + timer).
    wait: seconds to wait for a closing Steam to finish exiting."""
    st = paths.load_state()
    pending, back = list(st.get("pending_adopt") or {}), list(st.get("pending_unadopt") or {})
    if not pending and not back:
        return 0
    deadline = time.time() + wait
    while steam.steam_running():
        if time.time() >= deadline:
            return 0
        time.sleep(2)
    for appid in pending:
        try:
            adopt(appid)
            paths.notify("Game Keeper", f"{steam.app_name(appid)} is tuned from its next start.")
        except (SystemExit, Exception) as e:
            paths.log(f"pending adopt {appid} failed: {e}")
            with paths.edit_state() as st:
                st.setdefault("pending_adopt", {}).pop(appid, None)
    for appid in back:
        try:
            unadopt(appid)
            paths.notify("Game Keeper", f"{steam.app_name(appid)} starts the way it did before Game Keeper.")
        except (SystemExit, Exception) as e:
            paths.log(f"pending unadopt {appid} failed: {e}")
            with paths.edit_state() as st:
                st.setdefault("pending_unadopt", {}).pop(appid, None)
    return 0


RUN = re.compile(r"(?:\S*/)?gamekeeper run\s+")


def without_us(cur, adopted):
    """The launch options without Game Keeper: what they were, unless they were changed since (then only its own
    words go)."""
    if adopted and cur == adopted.get("new"):
        return adopted.get("original") or ""
    return RUN.sub("", cur, count=1)


def unadopt(appid):
    appid = str(appid)
    a = (paths.load_state().get("adopted") or {}).get(appid)
    cur = next((v for v in steam.get_launch_options(appid).values() if "gamekeeper" in (v or "")), None)
    if cur is None and not a:
        raise SystemExit(f"app {appid} was not adopted by gamekeeper")
    if cur is not None:
        if steam.steam_running():
            with paths.edit_state() as st:
                st.setdefault("pending_unadopt", {})[appid] = time.strftime("%Y-%m-%d %H:%M")
            print("Steam is running: it is applied right after Steam closes")
            return 0
        old = without_us(cur, a)
        steam.set_launch_options(appid, old)
        print(f"restored launch options: {old or '(empty)'}")
    with paths.edit_state() as st:
        for k in ("adopted", "pending_adopt", "pending_unadopt"):
            (st.get(k) or {}).pop(appid, None)
    return 0


def tune(appid, on):
    """The switch of the panel and of Settings: the game starts through Game Keeper, or as it did before. While Steam
    runs it waits for it to close; the other way round takes a waiting change back. A game whose shader cache Steam
    broke gets its own with it (check.py only gives one when it breaks again)."""
    appid = str(appid)
    with paths.edit_state() as st:
        for k in ("pending_adopt", "pending_unadopt"):
            (st.get(k) or {}).pop(appid, None)
    if on != steam.launches_tuned(appid):
        adopt(appid) if on else unadopt(appid)
    if on:
        with paths.edit_state() as st:
            when = (st.get("cache_warned") or {}).get(appid)
            if when and appid not in (st.get("private_cache") or {}):
                st.setdefault("private_cache", {})[appid] = {"since": time.strftime("%Y-%m-%d %H:%M"),
                                                             "reason": f"Steam's shader cache broke ({when})"}
    return 0


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    if argv and argv[0] == "run":  # no argparse: %command% args may look like flags
        return launch.run(argv[1:])
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="backslashreplace")      # (Steam's file can hold any bytes)
    ap = argparse.ArgumentParser(prog="gamekeeper", description="Keeps Steam/Proton games tuned.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("run", help="Steam launch options: gamekeeper run %%command%%")
    c = sub.add_parser("check", help="run the watcher now (what the timer does)")
    c.add_argument("--offline", action="store_true", help="skip the Proton release check")
    s0 = sub.add_parser("status", help="Proton builds, cache health, games, last sessions")
    s0.add_argument("--json", action="store_true", help="as JSON (Atom Settings reads it)")
    r = sub.add_parser("report", help="summary of a game's last session")
    r.add_argument("target", nargs="?", help="appid or session .json (default: newest)")
    a = sub.add_parser("adopt", help="switch a game's launch options to gamekeeper (waits for Steam to close)")
    a.add_argument("appid")
    a.add_argument("--dry-run", action="store_true")
    u = sub.add_parser("unadopt", help="restore a game's original launch options (waits for Steam to close)")
    u.add_argument("appid")
    tn = sub.add_parser("tune", help="let Game Keeper tune a game, or not (waits for Steam to close)")
    tn.add_argument("appid")
    tn.add_argument("mode", choices=["on", "off"])
    sub.add_parser("rollback", help="swap DW-Proton Latest and Previous")
    sub.add_parser("_pending", help=argparse.SUPPRESS)
    pc = sub.add_parser("cache", help="private NVIDIA cache for a game: on|off")
    pc.add_argument("appid")
    pc.add_argument("mode", choices=["on", "off"])
    s = sub.add_parser("_sample", help=argparse.SUPPRESS)
    s.add_argument("--pid", type=int, required=True)
    s.add_argument("--start", required=True)
    s.add_argument("--meta", required=True)
    s.add_argument("--interval", type=float, default=5.0)
    m = sub.add_parser("menu", help="the game menu's data for a running game (Atom's shell)")
    m.add_argument("--json", action="store_true")
    m.add_argument("--pid", type=int, default=0, help="the game window's process")
    m.add_argument("--appid", default="")
    pn = sub.add_parser("panel", help="the side panel's data: recent games, notices (Atom's shell)")
    pn.add_argument("--json", action="store_true")
    k = sub.add_parser("kill", help="force quit the game a process belongs to (its whole tree)")
    k.add_argument("pid", type=int)
    k.add_argument("--dry-run", action="store_true")
    sub.add_parser("version")
    ns = ap.parse_args(argv)

    if ns.cmd == "check":
        return check.check(network=not ns.offline)
    if ns.cmd == "status":
        if ns.json:
            import json
            print(json.dumps(report.summary()))
        else:
            report.status()
        return 0
    if ns.cmd == "report":
        return report.report(ns.target)
    if ns.cmd == "adopt":
        return adopt(ns.appid, ns.dry_run)
    if ns.cmd == "_pending":
        return apply_pending(wait=30)
    if ns.cmd == "unadopt":
        return unadopt(ns.appid)
    if ns.cmd == "tune":
        return tune(ns.appid, ns.mode == "on")
    if ns.cmd == "rollback":
        with paths.lock() as ok:
            if not ok:
                raise SystemExit("Game Keeper is looking for updates right now: try again in a minute")
            with paths.edit_state() as st:
                try:
                    bad, good = proton.rollback(st)
                except RuntimeError as e:
                    raise SystemExit(str(e)) from None
        print(f"DW-Proton Latest is now {good} again ({bad} kept as Previous and skipped "
              "until a newer release comes out)")
        return 0
    if ns.cmd == "cache":
        with paths.edit_state() as st:
            pcache = st.setdefault("private_cache", {})
            if ns.mode == "on":
                pcache[ns.appid] = {"since": time.strftime("%Y-%m-%d %H:%M"), "reason": "set by hand"}
            else:
                pcache.pop(ns.appid, None)
                st.setdefault("cache_warned", {})[ns.appid] = time.strftime("%Y-%m-%d %H:%M")
        print(f"private NVIDIA cache for {ns.appid}: {ns.mode} (from the next launch)")
        return 0
    if ns.cmd == "_sample":
        sampler.sample(ns.pid, ns.start, ns.meta, ns.interval)
        return 0
    if ns.cmd in ("menu", "panel"):
        import json
        print(json.dumps(ui.menu(ns.pid, ns.appid) if ns.cmd == "menu" else ui.panel()))
        return 0
    if ns.cmd == "kill":
        ended = ui.kill(ns.pid, ns.dry_run)
        print(("would end " if ns.dry_run else "ended ") + (" ".join(map(str, ended)) or "nothing"))
        return 0 if ended else 1
    if ns.cmd == "version":
        print(__version__)
        return 0
    return 2
