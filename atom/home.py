"""The launcher's own data (com.viviatech.launcher, "Atom Home"), what Kicker's models don't carry:

  games   Steam's art for the installed games (the library cache: cover, hero banner, logo, header), keyed
          by the desktop file Steam made for each game (Exec ... steam://rungameid/<appid>); art picked in Steam
          (its grid folders) wins, and is a non-Steam game's only art. User-supplied custom art under
          ~/.config/atom-plasma/game-art/<desktop-id-or-stem>/<role>.{png,jpg,jpeg,webp} also populates non-Steam
          games/apps in the Games tab and overrides Steam art role by role.
  usage   when each app was last used and how much (KActivities' score cache, what Kicker's recents read),
          keyed by desktop file id
  each game also carries Steam's own `played` (minutes) and `lastPlayed` (unix time) when Steam has them
  (userdata/<id>/config/localconfig.vdf, read only: the most recent of its accounts wins), plus two derived
  pictures kept under ~/.cache/rice/game-art/:
    - a trimmed copy of `logo` cut to visible pixels (alpha > 24; what's left of a glow fades to nothing there), with
      `logoSize: [w, h]` (falling back to the original path, with its size when readable, if it cannot be made)
    - `near`: a 774 px wide greyscale depth map of `hero`, made in the background by bin/depth.py only when the
      depth runtime and model are already installed

`rice.py launcher-data` writes it to ~/.cache/rice/launcher.json (atomically, only when it changed): the
launcher runs it as it opens and reads the file live (WatchedJson). Nothing here is slow: a directory walk
of the games' art and one read-only query."""
import contextlib
import hashlib
import json
import os
import re
import sqlite3
from contextlib import closing
import time
from pathlib import Path

from . import depth, util

HOME = Path.home()
STEAM_CACHE = HOME / ".local/share/Steam/appcache/librarycache"
STEAM_USERDATA = HOME / ".local/share/Steam/userdata"
CUSTOM_ART = util.CONFIG / "game-art"
ACTIVITY_DB = HOME / ".local/share/kactivitymanagerd/resources/database"
OUT = util.CACHE / "launcher.json"
GAME_ART = util.CACHE / "game-art"

LOGO_VERSION = 2
NEAR_VERSION = 1
_SEEN = 24                                  # a logo's alpha up to here is not worth showing: it's cut there, and fades to nothing there
_ALPHA_LUT = [0] * (_SEEN + 1) + [round((a - _SEEN) * 255 / (255 - _SEEN)) or 1 for a in range(_SEEN + 1, 256)]

# the art's file names, best first: newer games keep them in hashed subfolders, older ones flat
ART = {"portrait": ("library_600x900.jpg", "library_capsule.jpg"), "hero": ("library_hero.jpg",),
       "logo": ("logo.png",), "header": ("library_header.jpg", "header.jpg")}
CUSTOM_ROLES = ("portrait", "hero", "logo", "header")
CUSTOM_TYPES = (".png", ".jpg", ".jpeg", ".webp")


def app_dirs():
    """Where desktop files live, the user's first (XDG_DATA_HOME, Flatpak exports, then XDG_DATA_DIRS)."""
    data_home = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
    raw = [data_home / "applications", data_home / "flatpak/exports/share/applications"]
    for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":"):
        if d:
            raw.append(Path(d) / "applications")
    out, seen = [], set()
    for p in raw:
        key = str(p)
        if key not in seen and p.is_dir():
            seen.add(key)
            out.append(p)
    return out


def all_desktop_ids(dirs=None):
    """Every desktop file id visible in `dirs` (same naming rule as steam_games)."""
    out = set()
    for d in dirs if dirs is not None else app_dirs():
        for f in d.rglob("*.desktop"):
            out.add(str(f.relative_to(d)).replace("/", "-"))
    return out


def custom_art(did, root=None):
    """Custom art for any desktop id: <root>/<stem or id>/<role>.{png,jpg,jpeg,webp}."""
    root = Path(CUSTOM_ART if root is None else root)
    if not root.is_dir():
        return {}
    stem = did[:-len(".desktop")] if did.endswith(".desktop") else did
    out = {}
    for folder in (root / stem, root / did):
        if not folder.is_dir():
            continue
        for role in CUSTOM_ROLES:
            found = next((folder / f"{role}{t}" for t in CUSTOM_TYPES if (folder / f"{role}{t}").is_file()), None)
            if found:
                out[role] = str(found)
    return out


def steam_games(dirs=None):
    """desktop id -> Steam appid, for the desktop files Steam made (their Exec runs steam://rungameid/N)."""
    out = {}
    for d in dirs if dirs is not None else app_dirs():
        for f in sorted(d.rglob("*.desktop")):
            did = str(f.relative_to(d)).replace("/", "-")
            if did in out:
                continue
            try:
                m = re.search(r"^Exec=.*steam://rungameid/(\d+)", f.read_text(errors="replace"), re.M)
            except OSError:
                continue
            if m:
                out[did] = m.group(1)
    return out


def art(appid, cache=None):
    """A game's art in Steam's library cache: role -> file path ("" roles left out)."""
    root = Path(STEAM_CACHE if cache is None else cache) / str(appid)
    if not root.is_dir():
        return {}
    files = {}
    for f in sorted(root.rglob("*")):
        if f.is_file():
            files.setdefault(f.name, f)
    out = {}
    for role, names in ART.items():
        found = next((files[n] for n in names if n in files), None)
        if found:
            out[role] = str(found)
    return out


# the art the user picked in Steam (userdata/<account>/config/grid): a non-Steam game's only art, and what Steam
# shows instead of the library cache's for a store game. Named by the 32-bit app id; a non-Steam game's rungameid
# carries it in its top half (appid << 32 | 0x02000000).
GRID = {"portrait": "p", "hero": "_hero", "logo": "_logo", "header": ""}
GRID_TYPES = (".png", ".jpg", ".jpeg")


def grid_art(appid, userdata=None):
    """A game's custom art in Steam's grid folders: role -> file path (the most recently changed account wins)."""
    n = int(appid)
    key = str(n >> 32 if n > 0xFFFFFFFF else n)
    try:
        dirs = sorted(Path(STEAM_USERDATA if userdata is None else userdata).glob("*/config/grid"), key=lambda d: d.stat().st_mtime)
    except OSError:
        return {}
    out = {}
    for d in dirs:                                  # (oldest first: the newest account wins)
        for role, suffix in GRID.items():
            found = next((d / f"{key}{suffix}{t}" for t in GRID_TYPES if (d / f"{key}{suffix}{t}").is_file()), None)
            if found:
                out[role] = str(found)
    return out


def usage(db=None):
    """desktop id -> {"last": unix time, "score": KActivities' score}, every activity together."""
    out = {}
    try:
        with closing(sqlite3.connect(f"file:{ACTIVITY_DB if db is None else db}?mode=ro", uri=True)) as c:     # (a with on the connection alone commits, never closes)
            rows = c.execute("select targettedResource, cachedScore, lastUpdate from ResourceScoreCache "
                             "where targettedResource like 'applications:%'").fetchall()
    except sqlite3.Error:
        return out
    for res, score, last in rows:
        did = res[len("applications:"):]
        old = out.get(did, {"last": 0, "score": 0.0})
        out[did] = {"last": max(old["last"], int(last or 0)), "score": round(old["score"] + float(score or 0), 2)}
    return out


# A game's banner fills the launcher's top 78% (cropped to cover, from the top): how bright it gets under the
# hero's text and the rows (palette.zone_light), so the launcher's scrim is as strong as contrast needs.
# Measured once per file (LIGHT, keyed by path and modification time).
BANNER_ZONES = {"top": (0.5, 0.0, 0.87, 0.13), "hero": (0.13, 0.13, 0.55, 0.54), "rows": (0.13, 0.46, 0.87, 1.0)}
LIGHT = util.CACHE / "art-light.json"


def banner_light(path, known, st=None):
    if st is None:
        try:
            st = os.stat(path)
        except OSError:
            return None
    key = f"{path}:{st.st_mtime_ns}:{len(BANNER_ZONES)}"            # (new zones: measured again)
    if key not in known:
        from . import palette
        try:
            known[key] = palette.zone_light(path, BANNER_ZONES)
        except Exception:                   # (an unreadable picture: no measure, don't retry until it changes)
            known[key] = None
    return known[key]


def logo_key(path, st=None):
    if st is None:
        st = os.stat(path)
    return hashlib.sha1(f"logo:{LOGO_VERSION}:{path}:{st.st_mtime_ns}:{st.st_size}:{st.st_ino}".encode()).hexdigest()[:16]


def near_key(path, st=None):
    if st is None:
        st = os.stat(path)
    return hashlib.sha1(
        f"near:{NEAR_VERSION}:{depth.HERO_WIDE}:{depth.MODEL['sha256']}:{path}:{st.st_mtime_ns}:{st.st_size}:{st.st_ino}".encode()
    ).hexdigest()[:16]


def _trim_logo(src, key, art_cache):
    """Cut transparent margins (alpha <= 24) of `src` into `art_cache/<key>-logo.png`.
    Returns (cache_entry, cacheable)."""
    from PIL import Image
    orig_size = None
    try:
        with Image.open(src) as im:
            if im.width > 0 and im.height > 0:
                orig_size = [im.width, im.height]
            if "A" in im.getbands() or "transparency" in im.info:
                work = im.convert("RGBA")
                alpha = work.getchannel("A").point(_ALPHA_LUT)
                bbox = alpha.getbbox()
                work.putalpha(alpha)        # (a glow cut where it still shows would draw the edge of its picture)
            else:
                work = im.convert("RGB")
                bbox = (0, 0, work.width, work.height) if work.width > 0 and work.height > 0 else None
            if not bbox:
                return {"failed": True, "size": orig_size}, True
            trimmed = work.crop(bbox) if bbox != (0, 0, work.width, work.height) else work
            trimmed_size = [trimmed.width, trimmed.height]
    except Exception as e:
        util.warn("home: logo %s: %s", src, e)
        return {"failed": True, "size": orig_size}, True

    fname = f"{key}-logo.png"
    dest = art_cache / fname
    tmp = art_cache / f".{fname}.{os.getpid()}.tmp.png"
    try:
        art_cache.mkdir(parents=True, exist_ok=True)
        trimmed.save(tmp, format="PNG", compress_level=1)
        tmp.replace(dest)
    except OSError as e:
        util.warn("home: can't save trimmed logo %s: %s", dest, e)
        with contextlib.suppress(OSError):      # (the folder itself may be what's wrong)
            tmp.unlink(missing_ok=True)
        return {"failed": True, "size": orig_size}, False
    return {"file": fname, "size": trimmed_size}, True


def _valid_size(v):
    return isinstance(v, list) and len(v) == 2 and all(isinstance(n, int) and not isinstance(n, bool) and n > 0 for n in v)


def _list_dir(path):
    try:
        return set(os.listdir(path))
    except OSError:
        return set()


def steam_playtime(userdata=None):
    """{appid: {"played": minutes, "lastPlayed": unix}} from Steam's localconfig.vdf (its "apps" section: every
    game the account launched). Text VDF, read by line: an app id opens a block, its Playtime/LastPlayed keys follow."""
    out = {}
    try:
        files = sorted(Path(STEAM_USERDATA if userdata is None else userdata).glob("*/config/localconfig.vdf"), key=lambda f: f.stat().st_mtime)
    except OSError:
        return out
    for f in files:                                 # (oldest first: the newest account wins)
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
                key = "played" if m.group(1) == "Playtime" else "lastPlayed"
                out.setdefault(app, {})[key] = int(m.group(2))
    return out


def _discover_games(dirs=None, cache=None, userdata=None, custom=None, playtime=True):
    """{desktop_id: raw game dict (+ appid & playtime for Steam games)} before derived cache art."""
    cache = STEAM_CACHE if cache is None else cache
    userdata = STEAM_USERDATA if userdata is None else userdata
    custom = CUSTOM_ART if custom is None else custom
    games = {}
    played = steam_playtime(userdata) if playtime else {}
    for did, appid in steam_games(dirs).items():
        # custom art overrides Steam's grid art, which overrides Steam's library cache (role by role)
        a = {**art(appid, cache), **grid_art(appid, userdata), **custom_art(did, custom)}
        games[did] = dict(a, appid=appid, **played.get(appid, {}))
    if Path(custom).is_dir():
        for did in sorted(all_desktop_ids(dirs)):
            if did in games:
                continue
            a = custom_art(did, custom)
            if not a:
                continue
            games[did] = dict(a)
    return games


def pending_near(dirs=None, cache=None, userdata=None, custom=None, art_cache=None):
    """[(hero_path, out_path, fail_path)] for installed games whose hero depth map is missing and not failed."""
    art_cache = Path(GAME_ART if art_cache is None else art_cache)
    existing = _list_dir(art_cache)
    games = _discover_games(dirs=dirs, cache=cache, userdata=userdata, custom=custom, playtime=False)
    out, seen = [], set()
    for g in games.values():
        hero = g.get("hero")
        if not hero:
            continue
        try:
            st = os.stat(hero)
        except OSError:
            continue
        nkey = near_key(hero, st)
        if nkey in seen:
            continue
        seen.add(nkey)
        near_name = f"{nkey}-near.png"
        fail_name = f"{nkey}-near.failed"
        if near_name in existing or fail_name in existing:
            continue
        out.append((hero, art_cache / near_name, art_cache / fail_name))
    return out


def _build(dirs=None, cache=None, db=None, userdata=None, custom=None, art_cache=None):
    art_cache = Path(GAME_ART if art_cache is None else art_cache)
    games = _discover_games(dirs=dirs, cache=cache, userdata=userdata, custom=custom, playtime=True)
    known = util.load_json(LIGHT, {})
    if not isinstance(known, dict):
        known = {}
    before_light = dict(known)
    active_light = set()

    meta_path = art_cache / "logos.json"
    meta = util.load_json(meta_path, {})
    if not isinstance(meta, dict):
        meta = {}
    before_meta = dict(meta)
    existing = _list_dir(art_cache)
    active_logos, active_nears = set(), set()
    missing_near, seen_near = [], set()

    for g in games.values():
        logo = g.get("logo")
        if logo:
            try:
                lst = os.stat(logo)
            except OSError:
                lst = None
            if lst is not None:
                lkey = logo_key(logo, lst)
                active_logos.add(lkey)
                fname = f"{lkey}-logo.png"
                entry = meta.get(lkey)
                hit = (isinstance(entry, dict)
                       and ((entry.get("failed") is True)
                            or (entry.get("file") == fname and fname in existing and _valid_size(entry.get("size")))))
                if not hit:
                    entry, cacheable = _trim_logo(logo, lkey, art_cache)
                    if cacheable:
                        meta[lkey] = entry
                    if entry.get("file"):
                        existing.add(entry["file"])
                if not entry.get("failed") and entry.get("file"):
                    g["logo"] = str(art_cache / entry["file"])
                    g["logoSize"] = entry["size"]
                elif _valid_size(entry.get("size")):
                    g["logoSize"] = entry["size"]

        hero = g.get("hero")
        if hero:
            try:
                hst = os.stat(hero)
            except OSError:
                hst = None
            if hst is not None:
                active_light.add(f"{hero}:{hst.st_mtime_ns}:{len(BANNER_ZONES)}")
                light = banner_light(hero, known, hst)
                if light:
                    g["light"] = light
                nkey = near_key(hero, hst)
                active_nears.add(nkey)
                near_name = f"{nkey}-near.png"
                fail_name = f"{nkey}-near.failed"
                if near_name in existing:
                    g["near"] = str(art_cache / near_name)
                elif fail_name not in existing and nkey not in seen_near:
                    seen_near.add(nkey)
                    missing_near.append(hero)

    # prune stale cache entries and files of changed sources or games that are gone
    known = {k: v for k, v in known.items() if k in active_light}
    if known != before_light:
        try:
            util.write_if_changed(LIGHT, json.dumps(known) + "\n")
        except OSError as e:
            util.warn("home: can't save %s: %s", LIGHT, e)

    meta = {k: v for k, v in meta.items() if k in active_logos}
    if meta != before_meta:
        try:
            if meta:
                util.write_if_changed(meta_path, json.dumps(meta, sort_keys=True) + "\n")
                existing.add("logos.json")
            else:
                meta_path.unlink(missing_ok=True)
        except OSError as e:
            util.warn("home: can't save %s: %s", meta_path, e)

    if existing:
        keep = ({"logos.json"}
                | {f"{k}-logo.png" for k in active_logos}
                | {f"{k}-near.png" for k in active_nears}
                | {f"{k}-near.failed" for k in active_nears})
        for name in existing:
            if not name.startswith(".") and name.endswith(("-logo.png", "-near.png", "-near.failed")) and name not in keep:
                try:
                    (art_cache / name).unlink(missing_ok=True)
                except OSError:
                    pass

    return {"games": games, "usage": usage(db)}, missing_near


def build(dirs=None, cache=None, db=None, userdata=None, custom=None, art_cache=None):
    return _build(dirs=dirs, cache=cache, db=db, userdata=userdata, custom=custom, art_cache=art_cache)[0]


def write(trigger=True, dirs=None, cache=None, db=None, userdata=None, custom=None, art_cache=None):
    """`rice.py launcher-data`: write the file if anything changed; says where it is.
    Starts the background game-art depth job only when something is missing and depth is installed."""
    with util.locked("launcher"):
        data, missing = _build(dirs=dirs, cache=cache, db=db, userdata=userdata, custom=custom, art_cache=art_cache)
        changed = util.write_if_changed(OUT, json.dumps(dict(data, version=1), sort_keys=True, indent=1))
        if changed:
            # the time of the last change rides along without making every run a change
            meta = OUT.with_name("launcher.updated")
            meta.write_text(str(int(time.time())))
    if trigger and missing and depth.installed():
        depth.start_games()
    return str(OUT)
