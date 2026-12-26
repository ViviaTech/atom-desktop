#!/usr/bin/env python3
"""Weather for the desktop (com.viviatech.desk): Open-Meteo, no API key, cached in
~/.cache/rice/weather.json and refreshed at most every 15 minutes.

    weather.py              print the weather (fetching first when the cache is stale)
    weather.py --force      fetch now
    weather.py find CITY    the place that name finds ("Porto", "Portland, Maine"), as JSON; null when there's none

Place: settings.json "weather": {"city": ...}, looked up once and remembered with its coordinates; without one the time
zone's city (atom/place.py). Atom Settings › Weather & calendar changes it.
"""
import fcntl
import json
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))   # (bin/..: the atom package)
from atom import lock, options, place, util  # noqa: E402

CACHE = util.CACHE
OUT = CACHE / "weather.json"
PLACE = CACHE / "weather-place.json"
MAX_AGE = 15 * 60
HOURS, DAYS = 6, 7


def get(url):
    with urllib.request.urlopen(url, timeout=10) as r:
        return json.loads(r.read().decode())


def where(city):
    """The coordinates of the chosen city, or of the time zone's when none is."""
    here = {} if city else place.here()
    city = city or here["city"]
    if not city:        # a ValueError, not an exit: main() keeps the last forecast
        raise ValueError("this computer's time zone says no city: choose one in Atom Settings, Weather & calendar")
    try:
        p = json.loads(PLACE.read_text())
        if p.get("query") == city:
            return p
    except (OSError, ValueError):
        pass
    if here.get("lat") is not None:
        return {"name": city, "lat": here["lat"], "lon": here["lon"]}
    hit = place.find(city)
    if not hit:
        raise ValueError(f"no place called {city!r}")
    p = {"query": city, "name": hit["name"], "lat": hit["lat"], "lon": hit["lon"]}
    PLACE.write_text(json.dumps(p))
    return p


def fetch():
    p = where(options.get("weather.city"))
    q = {"latitude": p["lat"], "longitude": p["lon"], "timezone": "auto", "forecast_days": DAYS,
         "current": "temperature_2m,apparent_temperature,weather_code,is_day",
         "hourly": "temperature_2m,weather_code,precipitation_probability,is_day",
         "daily": "weather_code,temperature_2m_max,temperature_2m_min"}
    r = get("https://api.open-meteo.com/v1/forecast?" + urllib.parse.urlencode(q))
    cur, hr, day = r["current"], r["hourly"], r["daily"]
    now = cur["time"][:13]                          # "2026-10-16T19"
    i = next((k for k, t in enumerate(hr["time"]) if t[:13] > now), 0)
    hours = [{"h": hr["time"][k][11:13], "temp": round(hr["temperature_2m"][k]), "code": hr["weather_code"][k],
              "day": hr["is_day"][k], "pop": hr["precipitation_probability"][k]}
             for k in range(i, min(i + HOURS, len(hr["time"])))]
    days = [{"date": d, "code": c, "hi": round(hi), "lo": round(lo)}
            for d, c, hi, lo in zip(day["time"], day["weather_code"], day["temperature_2m_max"], day["temperature_2m_min"])]
    out = {"place": p["name"], "updated": int(time.time()),
           "now": {"temp": round(cur["temperature_2m"]), "feels": round(cur["apparent_temperature"]),
                   "code": cur["weather_code"], "day": cur["is_day"]},
           "hi": days[0]["hi"], "lo": days[0]["lo"], "hours": hours, "days": days}
    util.write_if_changed(OUT, json.dumps(out))
    lock.write_weather(out)
    return out


def main():
    if sys.argv[1:2] == ["find"]:
        try:
            print(json.dumps(place.find(" ".join(sys.argv[2:]))))
        except (OSError, ValueError) as e:
            sys.exit(f"weather: {e}")
        return
    CACHE.mkdir(parents=True, exist_ok=True)
    force = "--force" in sys.argv
    with open(CACHE / "weather.lock", "w") as lock:      # three desktops ask at once: one fetch
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            data = json.loads(OUT.read_text())
            fresh = time.time() - data.get("updated", 0) < MAX_AGE
        except (OSError, ValueError):
            data, fresh = None, False
        if force or not fresh:
            try:
                data = fetch()
            except (OSError, ValueError, KeyError) as e:     # offline: keep the last one
                if data is None:
                    sys.exit(f"weather: {e}")
    print(json.dumps(data))


if __name__ == "__main__":
    main()
