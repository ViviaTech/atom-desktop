"""agenda.py: Portugal's holidays (Easter-based ones included; other countries': test_place.py) and iCal events (recurrence, all-day,
time zones) as the clock's calendar reads them; and the calendars somebody connects (atom/calendars.py): what an address turns
out to be, several at once, one that's gone, and that no address ever leaves the file it's kept in."""
import datetime as dt
import http.server
import io
import json
import os
import sys
import tempfile
import threading
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "bin"))
import agenda  # noqa: E402
from atom import calendars, util  # noqa: E402

FIX = ROOT / "tests/fixtures/agenda.ics"


class Holidays(unittest.TestCase):
    def test_easter(self):
        for y, want in ((2024, (3, 31)), (2025, (4, 20)), (2026, (4, 5)), (2027, (3, 28))):
            self.assertEqual(agenda.easter(y), dt.date(y, *want))

    def test_portugal_2026(self):
        h = agenda.holidays(2026)
        self.assertEqual(h[dt.date(2026, 4, 3)], "Good Friday")
        self.assertEqual(h[dt.date(2026, 6, 4)], "Corpus Christi")
        self.assertEqual(h[dt.date(2026, 6, 13)], "Santo António")
        self.assertEqual(h[dt.date(2026, 12, 8)], "Immaculate Conception")
        self.assertEqual(len(h), 14)
        self.assertNotIn(dt.date(2026, 6, 13), agenda.holidays(2026, ""))


class Events(unittest.TestCase):
    def setUp(self):
        self.tz = os.environ.get("TZ")
        os.environ["TZ"] = "Europe/Lisbon"
        import time
        time.tzset()

    def tearDown(self):
        import time
        if self.tz is None:
            os.environ.pop("TZ", None)
        else:
            os.environ["TZ"] = self.tz
        time.tzset()

    def test_ics(self):
        name, ev = calendars.parse(FIX.read_bytes(), dt.date(2026, 11, 1), dt.date(2026, 12, 1))
        study = [e for e in ev if e["title"] == "42 study group"]
        self.assertEqual([e["start"][:16] for e in study],
                         ["2026-11-02T18:00", "2026-11-09T18:00", "2026-11-16T18:00", "2026-11-23T18:00"])
        self.assertTrue(all(e["location"] == "42 Lisboa" and not e["allDay"] for e in study))
        off = next(e for e in ev if e["title"] == "ViVia offsite")
        self.assertEqual((off["start"], off["end"], off["allDay"]), ("2026-11-20", "2026-11-21", True))
        call = next(e for e in ev if e["title"] == "Call with the US")
        self.assertEqual(call["start"], "2026-11-10T15:00+00:00")       # Lisbon is UTC in November
        self.assertEqual(ev, sorted(ev, key=lambda x: (x["start"], x["title"])))
        self.assertEqual(name, "Personal")


class Server(http.server.BaseHTTPRequestHandler):
    """/<name>.ics: a calendar of that name with one event tomorrow; /page: a web page; anything else isn't there."""
    down = False

    def do_GET(self):
        name = self.path.strip("/").partition(".")[0]
        code = 503 if self.down else 200 if self.path.endswith(".ics") or name == "page" else 404
        day = dt.date.today() + dt.timedelta(days=1)
        body = "<html>Sign in</html>" if name == "page" else "\r\n".join([
            "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//t//", f"X-WR-CALNAME:{name}", "BEGIN:VEVENT", f"UID:{name}@t",
            f"SUMMARY:About {name}", f"DTSTART;VALUE=DATE:{day:%Y%m%d}", "END:VEVENT", "END:VCALENDAR", ""])
        self.send_response(code)
        self.end_headers()
        self.wfile.write(body.encode())

    def log_message(self, *_):
        pass


class Calendars(unittest.TestCase):
    def setUp(self):
        self.http = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Server)
        threading.Thread(target=self.http.serve_forever, daemon=True).start()
        self.addCleanup(self.http.server_close)
        self.addCleanup(self.http.shutdown)
        self.at = f"http://127.0.0.1:{self.http.server_port}"
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.dir = Path(d.name)
        for obj, name, value in ((calendars, "SECRETS", self.dir / "conf/secrets.json"), (calendars, "FEED", self.dir / "calendar.json"),
                                 (agenda, "OUT", self.dir / "calendar.json"), (agenda, "CACHE", self.dir), (Server, "down", False),
                                 (util, "settings", lambda: {"calendar": {"holidays": "none"}})):
            p = mock.patch.object(obj, name, value)
            p.start()
            self.addCleanup(p.stop)

    def run_(self, *args, typed=""):
        out = io.StringIO()
        with mock.patch.object(sys, "argv", ["agenda.py", *args]), mock.patch.object(sys, "stdin", io.StringIO(typed)), redirect_stdout(out):
            agenda.main()
        return json.loads(out.getvalue() or "null")

    def connect(self, *names):
        self.run_("connect", typed=json.dumps({"add": [{"url": f"{self.at}/{n}.ics", "name": n} for n in names]}))

    def test_what_an_address_is(self):
        work = self.run_("look", typed=f"  {self.at}/Work.ics\n")
        self.assertEqual((work["name"], work["events"], work["url"]), ("Work", 1, f"{self.at}/Work.ics"))
        self.assertIn("web page", self.run_("look", typed=self.at + "/page")["error"])
        self.assertIn("Copy it again", self.run_("look", typed=self.at + "/gone")["error"])
        for nonsense in ("", "work", "file:///etc/passwd", "https://", "https://a.b/c d"):
            self.assertIn("no calendar address", self.run_("look", typed=nonsense)["error"], nonsense)
        self.assertEqual(calendars.address("webcal://p1.icloud.com/x.ics"), "https://p1.icloud.com/x.ics")
        self.connect("Work")
        self.assertIn("already", self.run_("look", typed=self.at + "/Work.ics")["error"])

    def test_several_and_one_that_is_gone(self):
        self.connect("Work", "Family")
        got = self.run_("--force")
        self.assertEqual([(f["name"], f["ok"], f["events"]) for f in got["feeds"]], [("Work", True, 1), ("Family", True, 1)])
        self.assertEqual({(e["title"], e["calendar"]) for e in got["events"]}, {("About Work", "Work"), ("About Family", "Family")})
        Server.down = True
        off = self.run_("--force")
        self.assertEqual(off["events"], got["events"])                     # (the ones it had)
        self.assertEqual([f["ok"] for f in off["feeds"]], [False, False])
        self.assertIn("503", self.run_("calendars")[0]["error"])
        Server.down = False
        self.run_("connect", typed=json.dumps({"remove": [got["feeds"][0]["id"]]}))
        self.assertEqual([f["name"] for f in self.run_("calendars")], ["Family"])
        self.assertEqual([e["title"] for e in self.run_("--force")["events"]], ["About Family"])

    def test_an_address_stays_where_it_is(self):
        self.connect("Work", "gone/x")
        self.assertEqual(calendars.SECRETS.stat().st_mode & 0o777, 0o600)
        shown = json.dumps([self.run_("--force"), self.run_("calendars")]) + (self.dir / "calendar.json").read_text()
        self.assertNotIn(str(self.http.server_port), shown)
        calendars.SECRETS.write_text("{")                                  # a hand edit gone wrong
        with self.assertRaisesRegex(SystemExit, "can't be read"):
            self.connect("Family")
        self.assertEqual(calendars.SECRETS.read_text(), "{")

    def test_the_one_from_before(self):
        calendars.SECRETS.parent.mkdir()
        calendars.SECRETS.write_text(json.dumps({"calendar": {"ical": self.at + "/Work.ics"}, "other": 1}))
        self.assertEqual([f["name"] for f in self.run_("--force")["feeds"]], ["Work"])
        self.connect("Family")
        self.assertEqual([f["name"] for f in self.run_("--force")["feeds"]], ["Work", "Family"])
        self.assertEqual(json.loads(calendars.SECRETS.read_text())["other"], 1)


if __name__ == "__main__":
    unittest.main()
