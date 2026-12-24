"""atom/power.py: a session that ended to turn the PC off ends with it off, whatever blocked it. On buses of its own, with
power_host.py's logind: nothing here can reach the machine's."""
import contextlib
import json
import os
import pwd
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

from atom import power, util
from atom.gamekeeper import launch

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
KDE_HELPER = "/usr/bin/plasma-shutdown"
MARK = ["test-mark", "power_host", "", "block", 0, 1]      # (in every blocks.json: whose logind this is)


def can_run():
    probe = [sys.executable, "-c", "import dbus, gi"]
    return all(map(shutil.which, ("dbus-daemon", "busctl"))) and subprocess.run(probe, capture_output=True).returncode == 0


@unittest.skipUnless(can_run(), "needs dbus-daemon, busctl, python-dbus and python-gobject")
class EndOfTheSession(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix="atompw"))     # (short: a socket's path has 108 characters at most)
        self.addCleanup(shutil.rmtree, self.dir, True)
        for bus in ("system", "session"):
            conf = self.dir / f"{bus}.conf"
            conf.write_text(f'<busconfig><listen>unix:path={self.dir}/{bus}</listen><policy context="default">'
                            '<allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/>'
                            "</policy></busconfig>")
            self.start("dbus-daemon", f"--config-file={conf}", "--nofork")
        env = {"DBUS_SYSTEM_BUS_ADDRESS": f"unix:path={self.dir}/system", "DBUS_SESSION_BUS_ADDRESS": f"unix:path={self.dir}/session",
               "XDG_CONFIG_HOME": str(self.dir), "XDG_CONFIG_DIRS": str(self.dir), "QT_QPA_PLATFORM": "offscreen"}
        for p in (mock.patch.dict(os.environ, env), mock.patch.object(power, "NOTE", self.dir / "atom-power.ini"),
                  mock.patch.object(util, "warn"), mock.patch.object(util, "log"),
                  mock.patch.multiple(power, SETTLE=0.6, CLOSE=1.5, KILL=3, GIVE_UP=5)):
            p.start()
            self.addCleanup(p.stop)
        self.until(lambda: all((self.dir / b).exists() for b in ("system", "session")))
        self.blocks()

    def start(self, *cmd, **kw):
        p = subprocess.Popen(cmd, stdout=kw.pop("stdout", subprocess.DEVNULL), stderr=subprocess.DEVNULL, **kw)
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        return p

    def until(self, what, limit=10):
        end = time.monotonic() + limit
        while not what():
            self.assertLess(time.monotonic(), end, "it took too long")
            time.sleep(0.05)

    def blocks(self, *rows):
        (self.dir / "blocks.json").write_text(json.dumps([MARK, *rows]))

    def host(self, *args):
        self.log = self.dir / "host.log"
        with open(self.log, "w") as f:
            p = self.start(sys.executable, str(HERE / "power_host.py"), str(self.dir), *args, stdout=f)
        self.until(lambda: "ready" in self.log.read_text())
        self.assertEqual(power.blocks("test-mark"), [power.Block(*MARK)], "this isn't the test's own logind")
        return p

    def holding(self, seconds, uid=None):
        """A program that blocks shutdown and goes by itself after a while."""
        p = self.start("sleep", str(seconds))
        self.blocks(["idle:sleep:shutdown", "game", "a game is running", "block", os.getuid() if uid is None else uid, p.pid])
        return p

    def finish(self, *reap):
        def sleep(s):
            time.sleep(s)
            for p in reap:
                p.poll()
        return power.finish(sleep=sleep)

    def test_a_log_out_is_left_alone(self):
        self.host()
        subprocess.run(["busctl", "--user", "call", *power.SYSTEMD[1:], "StopUnit", "ss", "graphical-session.target", "fail"],
                       check=True, capture_output=True)
        self.assertEqual(self.finish(), "logged out")

    def test_the_unit_started_again_does_nothing(self):
        self.host()
        self.assertEqual(self.finish(), "still here")

    def test_refused_then_free(self):
        p = self.holding(1.2)
        self.host("--helper")
        power.note("shutdown")
        self.assertEqual(self.finish(p), "done")
        self.assertIn("logind PowerOff ok", self.log.read_text())
        self.assertIsNotNone(p.poll())

    def test_a_restart_stays_a_restart(self):
        self.host("--helper")
        power.note("reboot")
        self.assertEqual(self.finish(), "done")
        self.assertIn("logind Reboot ok", self.log.read_text())
        self.assertNotIn("PowerOff", self.log.read_text())

    def test_what_stays_and_blocks_is_closed(self):
        p = self.holding(60)
        self.host("--helper")
        power.note("shutdown")
        self.assertEqual(self.finish(p), "done")
        self.assertEqual(p.poll(), -15)

    def test_somebody_elses_block_ends_at_the_login_screen(self):
        p = self.holding(60, uid=os.getuid() + 1)
        host = self.host("--helper")
        power.note("shutdown")
        self.assertEqual(self.finish(p), "login screen")
        self.assertIsNone(p.poll())                         # not ours to close
        self.until(lambda: host.poll() is not None)         # KDE's helper is gone: the session ends
        self.assertNotIn("ok", self.log.read_text())

    def test_nobody_noted_what_was_asked(self):
        host = self.host("--helper")
        power.arm()
        self.assertEqual(self.finish(), "login screen")
        self.until(lambda: host.poll() is not None)

    @unittest.skipUnless(Path(KDE_HELPER).exists(), "needs plasma-workspace")
    def test_with_kdes_own_helper(self):
        """The whole way, as it goes wrong without Atom: KDE stops the desktop, logind refuses, KDE's helper stays."""
        p = self.holding(4)
        self.host()
        kde = self.start(KDE_HELPER)
        self.until(power._helper)
        self.assertTrue(power.go("shutdown"))
        self.until(lambda: "logind PowerOff refused" in self.log.read_text())
        self.assertIsNone(kde.poll())
        self.assertEqual(self.finish(p), "done")
        self.assertIn("logind PowerOff ok", self.log.read_text())

    def test_an_update_is_named_before_anything_closes(self):
        p = self.holding(60, uid=os.getuid() + 1)
        self.host()
        with mock.patch.object(power, "_offer", return_value=False) as offer:
            self.assertTrue(power.go("shutdown"))
        self.assertIn("a game is running", offer.call_args[0][1])
        self.assertNotIn("systemd stops", self.log.read_text())
        self.assertIsNone(p.poll())
        self.assertFalse(power.NOTE.exists())


    def test_what_the_page_may_offer(self):
        self.host()
        (self.dir / "sessions.json").write_text(json.dumps([["1", os.getuid(), "me", "user"], ["2", 60578, "greeter", "greeter"]]))
        with mock.patch.object(power, "_people", return_value={os.getuid(): None}):
            self.assertEqual(power.can(), {"hibernate": True, "switch": False, "others": []})       # (alone on it)
        with mock.patch.object(power, "_people", return_value={os.getuid(): None, 1234: None}):
            self.assertTrue(power.can()["switch"])
        them = next(p for p in pwd.getpwall() if p.pw_uid != os.getuid())
        (self.dir / "sessions.json").write_text(json.dumps([["1", os.getuid(), "me", "user"], ["7", them.pw_uid, "them", "user"], ["8", them.pw_uid, "them", "user"]]))
        self.assertEqual(power.others(), [(them.pw_gecos.split(",")[0].split() or [them.pw_name])[0]])      # (once, however often)
        run = util.run
        with mock.patch.object(util, "run", side_effect=lambda *c, **kw: locked.append(c) if c[0] == "loginctl" else run(*c, **kw)):
            locked = []                         # (never a real lock)
            self.assertTrue(power.switch())
        self.assertEqual(locked, [("loginctl", "lock-session")])
        self.until(lambda: "seat SwitchToGreeter" in self.log.read_text())

    def test_hibernate_names_what_keeps_the_pc_awake(self):
        self.holding(60)
        self.host()
        with mock.patch.object(power, "_offer", return_value=False) as offer:
            self.assertTrue(power.go("hibernate"))
        self.assertEqual(offer.call_args[0][2], "Hibernate anyway")


class Notes(unittest.TestCase):
    def test_both_ways_of_writing_it(self):
        with tempfile.TemporaryDirectory() as d, mock.patch.object(power, "NOTE", Path(d) / "atom-power.ini"):
            self.assertIsNone(power.noted())
            power.note("reboot")
            self.assertEqual(power.noted(), "reboot")
            power.NOTE.write_text("[General]\naction = shutdown\n")
            self.assertEqual(power.noted(), "shutdown")
            power.note("logout")
            self.assertIsNone(power.noted())
            power.arm()
            self.assertFalse(power.NOTE.exists())

    def test_the_power_page_falls_back_on_kde(self):
        js = (ROOT / "qml/Rice/SessionActions.js").read_text()
        for action, member in power.ASK.items():
            self.assertRegex(js, re.escape(f'now: POWER + "{action}" + KDE + "{member}"'))
        for action in (*power.SLEEP, "switch"):
            self.assertIn(f'cmd: POWER + "{action}', js)


class GamesDontBlockIt(unittest.TestCase):
    def under(self, argv, env):
        with mock.patch.object(shutil, "which", lambda c: f"/usr/bin/{c}"):
            return launch._with_performance(argv, env)

    def test_a_game_only_keeps_the_screen_on(self):
        for argv in (["proton", "waitforexitandrun", "game.exe"], ["game-performance", "proton", "game.exe"]):
            env = {}
            cmd = self.under(argv, env)
            self.assertEqual(cmd[:3], ["/usr/bin/systemd-inhibit", "--what=idle", "--mode=block"])
            self.assertEqual([os.path.basename(a) for a in cmd].count("game-performance"), 1)
            self.assertEqual(env, {"GAME_PERFORMANCE_SCREENSAVER_ON": "1"})      # (its own block, of shutdown too, is off)

    def test_the_users_own_choice_stays(self):
        env = {"GAME_PERFORMANCE_SCREENSAVER_ON": "1"}
        self.assertEqual(self.under(["game.exe"], env), ["/usr/bin/game-performance", "game.exe"])

    @unittest.skipUnless(shutil.which("game-performance"), "CachyOS only")
    def test_game_performance_still_has_the_switch(self):
        self.assertIn("GAME_PERFORMANCE_SCREENSAVER_ON", Path(shutil.which("game-performance")).read_text())


if __name__ == "__main__":
    with contextlib.suppress(KeyboardInterrupt):
        unittest.main()
