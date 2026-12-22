"""Where the computer is (atom/place.py), and what the weather, the calendar and a first run make of it: the time zone and
the region settings are enough for a start, what somebody chose comes first, and nothing is made up when neither says."""
import io
import json
import os
import sys
import tempfile
import unittest
import urllib.parse
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(ROOT), str(ROOT / "bin")]
import agenda  # noqa: E402
import weather  # noqa: E402
from atom import first, place, util  # noqa: E402

ZONE_TAB = """# a comment\tEurope/Lisbon
DE\t+5230+01322\tEurope/Berlin\tmost of Germany
PT\t+3843-00908\tEurope/Lisbon\tPortugal (mainland)
US\t+404251-0740023\tAmerica/New_York\tEastern (most areas)
"""
# what the place search knows, by language
TOWNS = {"en": [("Lisbon", "PT", "Portugal", "Lisbon District", 517802, "PPLC"), ("Lisboa", "MZ", "Mozambique", "Sofala", None, "PPL"),
                ("Portland", "US", "United States", "Oregon", 652503, "PPLA2"), ("Portland", "US", "United States", "Maine", 68408, "PPL"),
                ("Lisboa", "CO", "Colombia", "Meta", None, "MT"), ("Málaga", "ES", "Spain", "Andalusia", 568305, "PPLA2")],
         "pt": [("Lisboa", "PT", "Portugal", "Distrito de Lisboa", 517802, "PPLC")]}


class Somewhere(unittest.TestCase):
    """A system set to a zone and to locales of ours, and a place search that needs no network."""

    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.dir = Path(d.name)
        (self.dir / "zones").mkdir()
        (self.dir / "zones/zone.tab").write_text(ZONE_TAB)
        (self.dir / "zones/iso3166.tab").write_text("#code\tname\nPT\tPortugal\nDE\tGermany\n")
        self.asked, self.offline = [], False
        self.settings = {}
        for target, name, value in (
                (place, "LOCALTIME", self.dir / "localtime"), (place, "ZONES", self.dir / "zones"),
                (place, "LOCALES", (self.dir / "plasma-localerc", self.dir / "locale.conf")), (place, "LANGUAGES", self.dir / "languages"),
                (place.urllib.request, "urlopen", self.search), (util, "settings", lambda: self.settings),
                (weather, "PLACE", self.dir / "weather-place.json")):
            p = mock.patch.object(target, name, value)
            p.start()
            self.addCleanup(p.stop)
        self.zone("Europe/Lisbon")

    def zone(self, name, system="", mine=""):
        (self.dir / "localtime").unlink(missing_ok=True)
        if name:
            os.symlink(f"/usr/share/zoneinfo/{name}", self.dir / "localtime")
        (self.dir / "locale.conf").write_text(system)
        (self.dir / "plasma-localerc").write_text(mine)

    def search(self, url, timeout):
        q = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(url).query))
        self.asked.append((q["name"], q["language"]))
        if self.offline:
            raise OSError("no network")
        hits = [{"id": hash((c, a)), "name": n, "country_code": c, "country": country, "admin1": a, "population": p, "feature_code": f,
                 "latitude": 1.0, "longitude": 2.0} for n, c, country, a, p, f in TOWNS.get(q["language"], ())
                if place._plain(n) == place._plain(q["name"])]
        return io.BytesIO(json.dumps({"results": hits}).encode())


class Here(Somewhere):
    def test_the_time_zones_city(self):
        self.assertEqual(place.here(), {"city": "Lisbon", "lat": 38.7167, "lon": -9.1333, "country": "PT"})
        self.zone("America/New_York")
        self.assertEqual(place.here(), {"city": "New York", "lat": 40.7142, "lon": -74.0064, "country": "US"})

    def test_a_zone_that_is_no_place(self):
        for zone in ("", "UTC", "Etc/UTC", "Etc/GMT+3"):
            with self.subTest(zone):
                self.zone(zone)
                self.assertEqual(place.here(), {"city": "", "lat": None, "lon": None, "country": ""})
        self.zone("Etc/UTC", "LANG=de_DE.UTF-8\n")
        self.assertEqual(place.here()["country"], "DE")

    def test_the_country_is_where_you_live_not_what_you_read(self):
        self.zone("Europe/Berlin", "LANG=en_US.UTF-8\n")
        self.assertEqual(place.here()["country"], "DE")
        self.zone("Europe/Berlin", 'LANG=en_US.UTF-8\nLC_ADDRESS="pt_PT.UTF-8"\nLC_TIME=en_DK.UTF-8\n')
        self.assertEqual(place.here()["country"], "PT")
        self.zone("Europe/Berlin", "LC_ADDRESS=pt_PT.UTF-8\n", "[Formats]\nLANG=en_US.UTF-8\nLC_ADDRESS=en_US.UTF-8\n")
        self.assertEqual(place.here()["country"], "US")


class Find(Somewhere):
    def test_the_biggest_of_that_name(self):
        self.assertEqual(place.find("portland")["label"], "Portland, Oregon, United States")
        self.assertEqual(place.find("Malaga")["name"], "Málaga")
        self.assertIsNone(place.find("Nowhere"))
        self.assertIsNone(place.find(" , "))

    def test_what_comes_after_the_comma(self):
        self.assertEqual(place.find("Portland, Maine")["label"], "Portland, Maine, United States")
        self.assertIsNone(place.find("Portland, France"))

    def test_in_the_language_spoken_here(self):
        self.assertEqual(place.find("Lisboa")["country"], "MZ")             # (nothing here says Portuguese)
        self.zone("Europe/Lisbon", "LANG=pt_PT.UTF-8\n")
        self.assertEqual(place.find("Lisboa")["label"], "Lisboa, Distrito de Lisboa, Portugal")
        (self.dir / "languages").mkdir()
        (self.dir / "languages/pt_PT").touch()
        self.zone("Europe/Lisbon", "LANG=en_US.UTF-8\n")
        self.assertEqual(place.find("Lisboa")["country"], "PT")


class Weather(Somewhere):
    def test_without_a_choice_its_the_time_zones(self):
        self.assertEqual(weather.where(""), {"name": "Lisbon", "lat": 38.7167, "lon": -9.1333})
        self.assertEqual(self.asked, [])

    def test_a_choice_is_looked_up_once(self):
        first_, again = weather.where("Portland, Maine"), weather.where("Portland, Maine")
        self.assertEqual((first_["name"], first_), ("Portland", again))
        self.assertEqual(len(self.asked), 1)
        self.assertEqual(weather.where("")["name"], "Lisbon")
        with self.assertRaises(ValueError):
            weather.where("Nowhere")

    def test_nowhere(self):
        self.zone("UTC")
        with self.assertRaisesRegex(ValueError, "Atom Settings"):
            weather.where("")


class Holidays(Somewhere):
    def days(self, old=None, **calendar):
        return agenda.all_holidays({"calendar": calendar, "weather": self.settings.get("weather", {})}, 2026, 2026, old or {})

    def reader(self, script):
        f = self.dir / "atom-settings"
        f.write_text("#!/bin/sh\n" + script)
        f.chmod(0o755)
        p = mock.patch.object(agenda, "READER", f)
        p.start()
        self.addCleanup(p.stop)

    def test_portugal_and_lisbons_own(self):
        got = self.days()
        self.assertEqual((got["region"], len(got["holidays"]), got["holidays"]["2026-06-13"]), ("pt", 14, "Santo António"))
        self.assertEqual(self.days(holidays="pt_pt")["holidays"], got["holidays"])
        self.assertNotIn("2026-06-13", self.days(municipal="")["holidays"])
        self.settings = {"weather": {"city": "Porto, Portugal"}}
        self.assertEqual(self.days()["holidays"].get("2026-06-24"), "São João")
        self.settings = {"weather": {"city": "Braga"}}
        self.assertEqual(len(self.days()["holidays"]), 13)

    def test_another_country(self):
        self.reader('[ "$*" = "--holidays de 2026 2026" ] && echo \'{"2026-10-03": "Tag der Deutschen Einheit"}\'\n')
        self.zone("Europe/Berlin")
        got = self.days()
        self.assertEqual(got, {"region": "de", "years": [2026, 2026], "holidays": {"2026-10-03": "Tag der Deutschen Einheit"}})
        self.reader("exit 1\n")
        self.assertEqual(self.days(got), got)               # (the ones it has are used again)
        with mock.patch.object(util, "warn") as warned:
            self.assertEqual(self.days(got, holidays="fr")["holidays"], {})
        self.assertTrue(warned.called)

    def test_nobodys(self):
        self.assertEqual(self.days(holidays="none")["holidays"], {})
        self.zone("UTC")
        self.assertEqual(self.days(), {"region": "", "years": [2026, 2026], "holidays": {}})


class FirstRun(Somewhere):
    def where(self, *typed):
        """The step, with what's typed at each question; what it asked, says and saved."""
        asked, left, saved = [], list(typed), {}

        def answer(prompt):
            asked.append(prompt)
            return left.pop(0) if left else ""
        with mock.patch.object(first, "answer", answer), mock.patch.object(util, "patch_settings", saved.update):
            return asked, first.where(), saved

    def test_enter_takes_the_guess_and_saves_nothing(self):
        asked, said, saved = self.where()
        self.assertIn("Lisbon, Portugal", asked[0])
        self.assertIn("Lisbon, Portugal", said)
        self.assertEqual((len(asked), saved), (1, {}))

    def test_a_city_in_another_country_brings_its_holidays(self):
        _, said, saved = self.where("Portland, Maine")
        self.assertEqual(said, "Portland, Maine, United States")
        self.assertEqual(saved, {"weather": {"city": "Portland, Maine"}, "calendar": {"holidays": "us"}})
        self.assertEqual(self.where("lisbon")[2], {"weather": {"city": "lisbon"}})

    def test_not_found_is_asked_again(self):
        asked, said, saved = self.where("Nowhere", "Lisbon")
        self.assertEqual((len(asked), said), (2, "Lisbon, Lisbon District, Portugal"))
        self.assertIn("Nowhere", asked[1])
        self.assertEqual(self.where("Nowhere")[2], {})

    def test_no_connection_keeps_what_was_typed(self):
        self.offline = True
        self.assertEqual(self.where("Braga")[2], {"weather": {"city": "Braga"}})

    def test_chosen_before_isnt_asked(self):
        self.settings = {"weather": {"city": "Porto"}}
        self.assertEqual(self.where()[:2], ([], "Porto"))

    def test_a_system_that_says_nothing(self):
        self.zone("UTC")
        asked, said, saved = self.where()
        self.assertIn("Which city", asked[0])
        self.assertIn("nowhere yet", said)
        self.assertEqual(saved, {})


if __name__ == "__main__":
    unittest.main()
