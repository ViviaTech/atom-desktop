"""How the desktop's clock looks (atom/deskclock.py): the looks there are, where a face goes on a desktop (off the icons'
corner, with a place left for the music card), what its screen's palette gets, and what the depth job adds. The window that
draws it: tests/test_desk_clock.py."""
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from atom import deskclock, depth, kde, layout, lock, screens, util
from test_lock import scene

FACE = 'import QtQuick\nimport "file://%s/qml/AtomLock/parts"\nLockFace { id_: "still" }\n' % util.ROOT


def off(a, b):
    """Two rectangles (x, y, w, h) that don't touch."""
    return not (a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3])


class Desk(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        t = self.t = Path(self.tmp.name)
        for obj, kv in ((util, {"HOME": t, "STATE": t / "state", "SETTINGS": t / "settings.json"}), (screens, {"CACHE": t / "cache", "STATE": t / "state"}),
                        (lock, {"CACHE": t / "cache", "USER_FACES": t / "faces"}), (kde, {"HOME": t}),
                        (depth, {"DIR": t / "depth", "QUEUE": t / "depth/queue.json", "start": lambda: self.started.append(1)})):
            for k, v in kv.items():
                p = mock.patch.object(obj, k, v)
                p.start()
                self.addCleanup(p.stop)
        p = mock.patch.dict("os.environ", {"XDG_CONFIG_HOME": str(t / ".config")})
        p.start()
        self.addCleanup(p.stop)
        self.started = []
        self.img = t / "a wall #1.png"
        self.d = scene(self.img)
        self.s = {"name": "DP-1", "image": str(self.img), "w": 1600, "h": 900, "main": True, "display": {"scale": 1.0}}

    def cfg(self, clock="monument", on=False):
        return {"desk": {"clock": clock}, "lock": {"face": "plasma"}, "modules": {"depth": {"mode": "on" if on else "off"}}}

    def pal(self, cfg):
        lay = screens.desk_layout(self.img, self.s)
        return lay, deskclock.dress({"primary": "#aabbcc", "_layout": lay, "_depth": {"mask": "x"}}, self.s, self.img, cfg)

    def test_the_looks_there_are(self):
        self.assertEqual([f["id"] for f in deskclock.styles()], ["quiet", "monument", "still", "orbit"])
        for i in ("mine", "quiet"):                 # (one of yours can't take the quiet clock's name)
            (self.t / "faces" / i).mkdir(parents=True)
            (self.t / "faces" / i / "Face.qml").write_text(FACE)
        self.assertEqual([f["id"] for f in deskclock.styles()], ["quiet", "monument", "still", "orbit", "mine"])
        for want, got in (("mine", "mine"), ("orbit", "orbit"), ("monolith", "quiet"), (None, "quiet"), ("plasma", "quiet")):
            self.assertEqual(deskclock.current(self.cfg(want)), got)
        self.assertEqual(deskclock.current({}), "quiet")
        self.assertEqual(deskclock.current(json.loads((util.ROOT / "settings.default.json").read_text())), "quiet")

    def test_the_icons_corner_stays_free(self):
        for w, h in ((2226, 1252), (1920, 1080), (3440, 1440), (1280, 1024)):
            sc = layout.analyse(self.img, w, h)
            for dm in (None, self.d):
                for where in lock.DESK:
                    p = lock.place(self.img, w, h, dm, where, sc)
                    corner = (0, 0, w / 2 - 8, h / 2 - 8)
                    o = p["orbit"]
                    self.assertTrue(off(lock._rect(p["still"]["box"]), corner), (w, h, p["still"]))
                    self.assertTrue(off((o["x"] - o["r"], o["y"] - o["r"], 2 * o["r"], 2 * o["r"]), corner), (w, h, o))
                    self.assertTrue(off(lock._rect(p["monument"]["date"]), corner), (w, h, p["monument"]["date"]))
                    if where == "icons":
                        for r in p["monument"]["digits"]:
                            self.assertTrue(off(r, corner), (w, h, r))
            # without icons Monument takes the whole width, as on the lock screen
            wide = lock.place(self.img, w, h, None, "desk", sc)["monument"]
            self.assertEqual(wide["digits"], lock.place(self.img, w, h, None, scene=sc)["monument"]["digits"])

    def test_a_tall_screen_has_no_room_beside_the_icons(self):
        p = lock.place(self.img, 1252, 2226, self.d, "icons")
        self.assertEqual(len(p["monument"]["digits"]), 4)

    def test_the_music_card_stands_beside_the_time(self):
        for w, h in ((2226, 1252), (1920, 1080), (3440, 1440), (1252, 2226)):
            p = lock.place(self.img, w, h, self.d, "desk")
            o = p["orbit"]
            for face, taken in (("monument", [*p["monument"]["digits"], lock._rect(p["monument"]["date"])]), ("still", [lock._rect(p["still"]["box"])]),
                                ("orbit", [(o["x"] - o["r"], o["y"] - o["r"], 2 * o["r"], 2 * o["r"])])):
                c = lock._rect(p[face]["media"])
                self.assertTrue(c[0] >= 0 and c[1] >= 0 and c[0] + c[2] <= w and c[1] + c[3] <= h, (w, h, face, c))
                self.assertTrue(all(off(c, t) for t in taken), (w, h, face, c, taken))

    def test_icons(self):
        self.assertFalse(deskclock.icons())                                     # (no such folder)
        desk = self.t / "Área de Trabalho"
        desk.mkdir()
        (self.t / ".config").mkdir()
        (self.t / ".config/user-dirs.dirs").write_text('# mine\nXDG_DESKTOP_DIR="$HOME/Área de Trabalho"\n')
        (desk / ".directory").write_text("")
        self.assertEqual((deskclock.icons(), deskclock.variant()), (False, "desk"))
        (desk / "notes.txt").write_text("")
        self.assertEqual((deskclock.icons(), deskclock.variant()), (True, "icons"))
        (self.t / ".config/user-dirs.dirs").write_text('XDG_DESKTOP_DIR="$HOME/"\n')      # (no desktop folder: the home itself)
        self.assertFalse(deskclock.icons())

    def test_the_quiet_clock_leaves_the_palette_alone(self):
        lay, p = self.pal(self.cfg("quiet"))
        self.assertEqual(p, {"primary": "#aabbcc", "_layout": lay, "_depth": {"mask": "x"}})
        self.assertEqual(deskclock.dress(dict(p, _clock={"face": "orbit"}), self.s, self.img, self.cfg("quiet")), p)      # (back from a face)

    def test_a_face_in_the_palette(self):
        lay, p = self.pal(self.cfg("orbit"))
        c = p["_clock"]
        self.assertEqual((c["face"], c["url"]), ("orbit", (lock.FACES / "orbit/Face.qml").as_uri()))
        self.assertEqual((c["d"]["w"], c["d"]["h"], c["d"]["primary"], c["d"]["masks"]), (1600, 900, "#aabbcc", {}))
        m = c["d"]["places"]["orbit"]["media"]
        self.assertEqual(p["_layout"]["media"], {k: m[k] for k in "xywh"})
        self.assertEqual((p["_layout"]["mediaAlign"], p["_layout"]["clock"], p["_layout"]["align"]), (m["align"], lay["clock"], lay["align"]))
        self.assertNotIn("_depth", p)
        json.dumps(p)

    def test_the_picture_is_read_once(self):
        with mock.patch.object(layout, "analyse", wraps=layout.analyse) as read:
            self.pal(self.cfg("monument"))
            self.assertEqual(read.call_count, 1)                                # (with the quiet clock's own layout)
            self.pal(self.cfg("still"))
            self.assertEqual(read.call_count, 1)

    def test_no_picture_no_face(self):
        p = {"primary": "#aabbcc", "_layout": None}
        self.assertEqual(deskclock.dress(p, self.s, None, self.cfg()), p)
        self.img.write_bytes(b"not a picture")
        self.assertNotIn("_clock", deskclock.dress(dict(p, _layout={"clock": {}}), self.s, self.img, self.cfg()))

    def test_the_depth_job(self):
        """The effect on: the job is asked for the faces' places on a desktop too; what it finds goes into the palette the
        screen wears and to the Theme page's cards."""
        cfg = self.cfg("monument", on=True)
        util.save_json(util.SETTINGS, cfg)
        util.STATE.mkdir(parents=True)
        lay, p = self.pal(cfg)
        self.assertEqual(p["_clock"]["d"]["masks"], {})
        f = util.STATE / "palette-DP-1.json"
        util.save_json(f, dict(p, _wallpaper=str(self.img)))
        deskclock.publish([self.s], {"DP-1": p}, cfg)
        self.assertTrue(depth.request([self.s], cfg))
        q = util.load_json(depth.QUEUE)["screens"][0]
        self.assertEqual((q["desk"], q["faces"], q["lock"]), (True, True, False))
        r = lock.compute(str(self.img), q, self.d, deskclock.variant())
        self.assertIn("monument", r["masks"])
        self.assertIsNone(lock.found(str(self.img), q))                         # (the lock screen's are its own)
        self.assertEqual(depth.apply([(q, {"image": str(self.img), "layout": lay, "depth": None})]), 1)
        c = util.load_json(f)["_clock"]["d"]
        self.assertTrue(c["masks"]["monument"].startswith("file://"))
        self.assertIsNotNone(c["places"]["monument"]["plane"])
        self.assertEqual(util.load_json(deskclock.last())["screens"]["DP-1"]["masks"], c["masks"])
        self.assertIsNotNone(deskclock.found(str(self.img), self.s))
        self.assertEqual(self.pal(self.cfg("monument"))[1]["_clock"]["d"]["masks"], {})             # (turned off: in front again)

    def test_the_theme_pages_cards(self):
        lay, p = self.pal(self.cfg("quiet"))
        util.STATE.mkdir(parents=True)
        self.assertTrue(deskclock.publish([self.s, dict(self.s, name="DP-2", image="")], {"DP-1": p}, self.cfg("quiet")))
        d = util.load_json(deskclock.last())
        self.assertEqual((d["main"], list(d["screens"])), ("DP-1", ["DP-1"]))
        s = d["screens"]["DP-1"]
        self.assertEqual(set(s["places"]), set(lock.ORDER))
        self.assertEqual((s["quiet"]["clock"], s["picture"]), (lay["clock"], self.img.as_uri()))
        i = deskclock.info(self.cfg("still"))
        self.assertEqual((i["current"], i["last"], len(i["styles"])), ("still", str(deskclock.last()), 4))
        self.img.unlink()                                                       # (a picture that's gone: what was found stays)
        deskclock.refresh(self.cfg())
        self.assertEqual(util.load_json(deskclock.last()), d)


if __name__ == "__main__":
    unittest.main()
