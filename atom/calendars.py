"""The person's own calendars: iCal addresses (Google's "secret address", Outlook's, iCloud's, Nextcloud's...), read only.

Such an address is a password to the calendar. It lives in ~/.config/atom-plasma/secrets.json, which only its owner can
read, comes in on standard input (never as an argument: every program sees those) and goes nowhere but to the calendar's
own server. What the rest of Atom gets to see of a calendar (here()) is its id, name, server and how it's doing.
bin/agenda.py fetches the events; Atom Settings (Weather & calendar) connects and removes.
"""
import datetime as dt
import hashlib
import json
import os
import urllib.error
import urllib.parse
import urllib.request

from . import util

SECRETS = util.CONFIG / "secrets.json"
FEED = util.CACHE / "calendar.json"         # what agenda.py made of them last
LIMIT = 30 * 1024 * 1024                    # (years of a busy calendar are a few MB)
SERVERS = {"calendar.google.com": "Google Calendar", "outlook.live.com": "Outlook", "outlook.office365.com": "Outlook",
           "outlook.office.com": "Outlook", "icloud.com": "iCloud", "proton.me": "Proton Calendar"}


class Problem(Exception):
    """Why a calendar can't be read, in words for the person."""


def address(text):
    """The address to fetch for what was typed or pasted."""
    url = text.strip()
    if url[:9].lower() == "webcal://":
        url = "https://" + url[9:]
    parts = urllib.parse.urlsplit(url)
    if parts.scheme.lower() not in ("https", "http") or not parts.hostname or len(url.split()) != 1:
        raise Problem("That's no calendar address. They start with https:// or webcal://, and end in .ics most of the time.")
    return url


def id_of(url):
    return hashlib.sha256(url.encode()).hexdigest()[:10]


def server(url):
    host = (urllib.parse.urlsplit(url).hostname or "").lower()
    return next((name for end, name in SERVERS.items() if host == end or host.endswith("." + end)), host)


# ------------------------------------------------------------------ the list
def load():
    """[{"url", "name"}] in the order they were connected."""
    mine = (util.load_json(SECRETS, {}) or {}).get("calendar") or {}
    feeds = [{"url": f["url"], "name": f.get("name") or ""} for f in mine.get("feeds") or [] if f.get("url")]
    return feeds or ([{"url": mine["ical"], "name": ""}] if mine.get("ical") else [])       # ("ical": one was all there was)


def save(feeds):
    """(util.Refused over a file that can't be read.)"""
    data = util.load_json(SECRETS, {}) or {}
    data["calendar"] = {**{k: v for k, v in (data.get("calendar") or {}).items() if k != "ical"}, "feeds": feeds}
    SECRETS.parent.mkdir(parents=True, exist_ok=True)
    os.close(os.open(SECRETS, os.O_WRONLY | os.O_CREAT, 0o600))
    os.chmod(SECRETS, 0o600)                # (a save keeps the file's mode)
    util.save_choices(SECRETS, data)


def change(add=(), remove=()):
    """Connects addresses ({"url", "name"}) and lets others go (by id)."""
    feeds = [f for f in load() if id_of(f["url"]) not in remove]
    have = {f["url"] for f in feeds}
    save(feeds + [{"url": f["url"], "name": f.get("name") or ""} for f in add if f["url"] not in have])


def here():
    """What can be shown of them: [{"id", "name", "server", "ok", "error", "events"}], never an address."""
    last = {f.get("id"): f for f in (util.load_json(FEED, {}) or {}).get("feeds") or []}
    out = []
    for f in load():
        i = id_of(f["url"])
        was = last.get(i) or {}
        out.append({"id": i, "name": f["name"] or was.get("name") or server(f["url"]), "server": server(f["url"]),
                    "ok": was.get("ok", True), "error": was.get("error", ""), "events": was.get("events", 0)})
    return out


# ------------------------------------------------------------------ reading one
def fetch(url, timeout=15):
    """The calendar's bytes."""
    req = urllib.request.Request(url, headers={"User-Agent": "atom-desktop-calendar"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            data = r.read(LIMIT + 1)
    except urllib.error.HTTPError as e:
        e.close()
        if e.code in (401, 403, 404, 410):
            raise Problem("There's no calendar at that address (any more). Copy it again, all of it.") from None
        raise Problem(f"{server(url)} answered with an error ({e.code}). Try again later.") from None
    except (OSError, ValueError):           # (its words may hold the address: they stay here)
        raise Problem(f"{server(url)} can't be reached right now.") from None
    if len(data) > LIMIT:
        raise Problem("That calendar is too big to read.")
    if b"BEGIN:VCALENDAR" not in data[:4096].upper():
        raise Problem("That address opens a web page, not a calendar. Copy the one that ends in .ics: Google calls it "
                      "“Secret address in iCal format”.")
    return data


def _when(v):
    """An event boundary as (ISO string in local time, all-day?)."""
    if isinstance(v, dt.datetime):
        if v.tzinfo is None:
            v = v.replace(tzinfo=dt.datetime.now().astimezone().tzinfo)
        return v.astimezone().isoformat(timespec="minutes"), False
    return v.isoformat(), True


def parse(data, start, end):
    """(the calendar's own name, its events between two dates): recurring ones expanded, sorted by start."""
    try:
        import icalendar
        import recurring_ical_events
    except ImportError:
        raise Problem("Reading calendars needs two more packages: python-icalendar and python-recurring-ical-events.") from None
    try:
        cal = icalendar.Calendar.from_ical(data)
        found = recurring_ical_events.of(cal).between(start, end)
    except Exception as e:          # (whatever a broken file does to the parser)
        util.log("calendar: can't be parsed: %s", type(e).__name__)
        raise Problem("That calendar can't be read: its file is damaged.") from None
    out = []
    for ev in found:
        s = ev.get("DTSTART")
        if s is None:
            continue
        e = ev.get("DTEND")
        s_iso, all_day = _when(s.dt)
        if e is not None:
            e_iso, _ = _when(e.dt)
        elif all_day:
            e_iso = (s.dt + dt.timedelta(days=1)).isoformat()
        else:
            e_iso = s_iso
        out.append({"title": str(ev.get("SUMMARY", "") or "(no title)"), "start": s_iso, "end": e_iso, "allDay": all_day,
                    "location": str(ev.get("LOCATION", "") or "")})
    out.sort(key=lambda x: (x["start"], x["title"]))
    return str(cal.get("X-WR-CALNAME", "") or "").strip(), out


def ahead(events):
    """How many of them aren't over by today."""
    today = dt.date.today().isoformat()
    return sum(e["end"][:10] >= today for e in events)


def look(text, start, end):
    """What's at an address somebody pasted: {"url", "id", "name", "server", "events"}."""
    url = address(text)
    if any(f["url"] == url for f in load()):
        raise Problem("That one is connected already.")
    name, events = parse(fetch(url), start, end)
    return {"url": url, "id": id_of(url), "name": name or server(url), "server": server(url), "events": ahead(events)}
