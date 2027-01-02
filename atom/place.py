"""Where this computer is, for the weather and the holidays: what the system says already, its time zone and its region
settings. Nobody is asked, nothing is looked up from the address on the network.

  here()        the time zone's city with its coordinates, and the country
  find(text)    a city by name, through Open-Meteo's place search ("Porto", or "Porto, Portugal" when there are more)

What a person chose is in settings.json, "weather": {"city"} and "calendar": {"holidays"}, and comes before it."""
import os
import re
import unicodedata
from pathlib import Path

from .util import HOME


def __getattr__(name):
    if name == "urllib":
        import urllib.parse
        import urllib.request
        globals()["urllib"] = urllib
        return urllib
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")

LOCALTIME = Path("/etc/localtime")
ZONES = Path("/usr/share/zoneinfo")
# Plasma's own region settings, then the system's (Arch and Fedora, Debian)
LOCALES = (HOME / ".config/plasma-localerc", Path("/etc/locale.conf"), Path("/etc/default/locale"))
# the parts of a locale that say where somebody lives, before the language they read
REGIONAL = ("LC_ADDRESS", "LC_TELEPHONE", "LC_MONETARY", "LC_MEASUREMENT", "LC_PAPER")
LANGUAGES = Path("/usr/share/i18n/locales")         # glibc's: pt_PT, de_BE, fr_BE...
SEARCH = "https://geocoding-api.open-meteo.com/v1/search?"


def _zone():
    """The time zone's name ("Europe/Lisbon"); "" when the system has none."""
    try:
        return os.readlink(LOCALTIME).partition("zoneinfo/")[2]
    except OSError:
        return ""


def _degrees(s):
    """zone.tab's ±DDMM[SS] or ±DDDMM[SS] in degrees."""
    digits, whole = s[1:], 2 if len(s) in (5, 7) else 3
    v = int(digits[:whole]) + int(digits[whole:whole + 2]) / 60 + int(digits[whole + 2:] or 0) / 3600
    return round(-v if s[0] == "-" else v, 4)


def _zone_row(zone):
    """(country, latitude, longitude) of a time zone's city; None for one that isn't a place (UTC) or has another name."""
    try:
        for line in (ZONES / "zone.tab").read_text().splitlines():
            f = line.split("\t")
            if len(f) > 2 and f[2] == zone and not line.startswith("#"):
                lat, lon = re.findall(r"[+-]\d+", f[1])
                return f[0], _degrees(lat), _degrees(lon)
    except OSError:
        pass
    return None


def _locale():
    """The region settings as {name: value}, the person's before the system's."""
    out = {}
    for f in LOCALES:
        try:
            text = f.read_text()
        except OSError:
            continue
        for k, v in re.findall(r"^\s*(L[A-Z_]+)=[\"']?([^\"'\n]*)", text, re.M):
            out.setdefault(k, v)
    return out


def _country_of(locale):
    m = re.match(r"[a-z]{2,3}_([A-Z]{2})\b", locale or "")
    return m[1] if m else ""


def country_name(code):
    """A country's English name; its code when the system has no list of them."""
    try:
        return next((n for c, _, n in (line.partition("\t") for line in (ZONES / "iso3166.tab").read_text().splitlines())
                     if c == code), code)
    except OSError:
        return code


def here():
    """{"city", "lat", "lon", "country"} (a two-letter code). What the system doesn't say is empty: a computer set to UTC
    has no city. The country is the region settings', then the time zone's, then the language's."""
    zone, loc = _zone(), _locale()
    row = _zone_row(zone)
    regional = next((c for c in (_country_of(loc.get(k)) for k in REGIONAL) if c), "")
    city = zone.rpartition("/")[2].replace("_", " ") if "/" in zone and not zone.startswith("Etc/") else ""
    return {"city": city, "lat": row[1] if row else None, "lon": row[2] if row else None,
            "country": regional or (row[0] if row else "") or _country_of(loc.get("LANG"))}


def _languages():
    """The languages somebody here may write a city's name in: theirs, their country's (when it has a few), English."""
    ours = [v[:2] for k, v in _locale().items() if k == "LANG" or k in REGIONAL]
    country = here()["country"]
    spoken = sorted(f.name[:2] for f in LANGUAGES.glob(f"??_{country}")) if country else []
    return [n for n in dict.fromkeys(ours + (spoken if len(spoken) < 4 else []) + ["en"]) if n.isalpha()]


def _plain(name):
    return "".join(c for c in unicodedata.normalize("NFKD", str(name).casefold()) if not unicodedata.combining(c))


def find(text):
    """The place somebody typed: {"name", "label", "country", "lat", "lon"}; None when there's none by that name. What
    comes after a comma picks one of several: a country, its code, a state. Among several of the same name it's the
    biggest. OSError when it can't be looked up now."""
    import json
    import urllib.parse
    import urllib.request
    name, *hints = [_plain(p.strip()) for p in text.split(",") if p.strip()] or [""]
    if not name:
        return None
    hits = {}
    for lang in _languages():       # (the search knows "Lisboa" only when it's asked in Portuguese)
        q = urllib.parse.urlencode({"name": text.split(",")[0].strip(), "count": 100 if hints else 10, "language": lang})
        with urllib.request.urlopen(SEARCH + q, timeout=10) as r:
            found = json.loads(r.read().decode()).get("results") or []
        for i, hit in enumerate(found):
            towns = str(hit.get("feature_code", "")).startswith("PPL")
            if not towns or any(h not in {_plain(hit.get(k, "")) for k in ("country", "country_code", "admin1")} for h in hints):
                continue
            same = _plain(hit["name"]) == name
            rank = (same, hit.get("population") or 0 if same else -i)
            hits[hit["id"]] = max(hits.get(hit["id"], (rank, hit)), (rank, hit), key=lambda x: x[0])
    if not hits:
        return None
    hit = max(hits.values(), key=lambda x: x[0])[1]
    parts = [hit["name"], hit.get("admin1", ""), hit.get("country", "")]
    label = [p for i, p in enumerate(parts) if p and p not in parts[:i]]
    return {"name": hit["name"], "label": ", ".join(label), "country": hit.get("country_code", ""),
            "lat": hit["latitude"], "lon": hit["longitude"]}
