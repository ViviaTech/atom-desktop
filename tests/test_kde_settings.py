"""The settings KDE keeps (atom/options/kdekeys.py), in KDE's own files: read where nobody wrote any, changed without touching what
else is in them, and put back. No program of KDE's is asked (tests/kdefiles.py)."""
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import kdefiles
from atom import apps, fonts, kde, options, pointers, sounds, util
from atom.options import kdekeys


class Files(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.told = []
        self.enterContext(mock.patch.object(util, "STATE", self.home / "state"))
        self.enterContext(mock.patch.object(util, "SETTINGS", self.home / "settings.json"))
        self.desks = kdefiles.stand_in(self, self.home, self.told.append)
        (self.home / ".config").mkdir()

    def file(self, name, text=None):
        f = self.home / ".config" / name
        if text is not None:
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text)
        return kde.kde_read(f)

    def kept(self, path):
        return kdekeys.KEPT[path].now(kdekeys.Files())

    def put(self, path, v):
        files = kdekeys.Files()
        kdekeys.KEPT[path].put(files, v)
        files.save()

    def test_a_font_keeps_its_size_and_the_size_its_font(self):
        self.file("kdeglobals", "[General]\nfont=Rubik,11,-1,5,600,0,0,0,0,0,0,0,0,0,0,1,SemiBold\nColorScheme=RiceA\n")
        self.assertEqual((self.kept("fonts.ui"), self.kept("fonts.size"), self.kept("fonts.mono")), ("Rubik", 11, "Hack"))
        self.put("fonts.ui", "Inter")
        has = self.file("kdeglobals")
        self.assertEqual(has[("General",)]["font"], "Inter,11,-1,5,600,0,0,0,0,0,0,0,0,0,0,1")          # (Rubik's SemiBold isn't Inter's)
        self.assertEqual(has[("General",)]["ColorScheme"], "RiceA")
        self.put("fonts.size", 12.5)
        g = self.file("kdeglobals")[("General",)]
        self.assertEqual([g[k].split(",")[:2] for k in ("font", "menuFont", "smallestReadableFont", "fixed")],
                         [["Inter", "12.5"], ["Inter", "12.5"], ["Inter", "10.5"], ["Hack" if "Hack" in g["fixed"] else "Noto Sans", "12.5"]])

    def test_first_fonts_are_only_for_who_has_none(self):
        self.file("kdeglobals", "[General]\nfont=Rubik,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1\n")
        kdekeys.first_fonts()
        self.assertEqual((self.kept("fonts.ui"), self.kept("fonts.mono")), ("Rubik", "JetBrainsMono Nerd Font"))

    def test_a_moment_keeps_what_else_its_event_does(self):
        self.assertEqual([self.kept(f"sounds.{m}") for m in ("login", "error", "shot")], [False, True, False])
        self.file("spectacle.notifyrc", "[Event/newScreenshotSaved]\nAction=Popup|Taskbar\n")
        self.put("sounds.shot", True)
        self.assertEqual(self.file("spectacle.notifyrc")[("Event/newScreenshotSaved",)], {"Action": "Sound|Popup|Taskbar", "Sound": "camera-shutter"})
        self.put("sounds.shot", False)
        self.assertEqual(self.file("spectacle.notifyrc")[("Event/newScreenshotSaved",)]["Action"], "Popup|Taskbar")
        self.assertFalse(self.kept("sounds.shot"))

    def test_the_buttons_change_sides_and_the_rest_stays(self):
        self.file("kwinrc", "[org.kde.kdecoration2]\nButtonsOnLeft=MF\nButtonsOnRight=HIAX\n")
        self.assertEqual((self.kept("windows.side"), self.kept("windows.buttons")), ("right", "three"))
        self.put("windows.side", "left")
        self.assertEqual(self.file("kwinrc")[("org.kde.kdecoration2",)], {"ButtonsOnLeft": "XIAMF", "ButtonsOnRight": "H"})
        self.put("windows.buttons", "close")
        self.assertEqual(self.file("kwinrc")[("org.kde.kdecoration2",)], {"ButtonsOnLeft": "XMF", "ButtonsOnRight": "H"})
        self.put("windows.side", "right")
        self.put("windows.buttons", "three")
        self.assertEqual(self.file("kwinrc")[("org.kde.kdecoration2",)], {"ButtonsOnLeft": "MF", "ButtonsOnRight": "HIAX"})

    def test_no_title_bar_and_back_keeps_its_height(self):
        self.put("windows.bar", "slim")
        self.put("windows.bar", "none")
        self.assertEqual(self.kept("windows.bar"), "none")
        self.assertEqual(self.file("klassy/klassyrc")[("TitleBarSpacing",)]["TitleBarTopMargin"], "1")
        self.put("windows.bar", "normal")
        self.assertEqual(self.kept("windows.bar"), "normal")

    def test_one_effect_at_a_time(self):
        self.assertEqual((self.kept("motion.minimize"), self.kept("motion.desks")), ("shrink", "slide"))
        for v in ("island", "fade", "shrink"):
            self.put("motion.minimize", v)
            self.assertEqual(self.kept("motion.minimize"), v)
            on = {k for k, x in self.file("kwinrc")[("Plugins",)].items() if x == "true"}
            self.assertEqual(on, {"island": {"magiclampEnabled"}, "fade": set(), "shrink": {"squashEnabled"}}[v])

    def test_the_speed_is_kdes_the_other_way_round(self):
        self.file("kdeglobals", "[KDE]\nAnimationDurationFactor=0.5\n")
        self.assertEqual(self.kept("motion.speed"), 2)
        for v in (0, 0.6, 1.5, 0.1):
            self.put("motion.speed", v)
            self.assertAlmostEqual(self.kept("motion.speed"), v)

    def test_the_evening(self):
        for v in ("sun", "times", "always", "never"):
            self.put("night.light", v)
            self.assertEqual(self.kept("night.light"), v)
        self.assertEqual(self.file("kwinrc")[("NightColor",)]["Active"], "false")
        for v in range(0, 101, 5):
            self.put("night.warmth", v)
            self.assertEqual(self.kept("night.warmth"), v)
        self.put("night.from", "19:30")
        self.assertEqual(self.file("knighttimerc")[("Times",)]["SunsetStart"], "19:30:00")

    def test_nonsense_in_kdes_files_is_as_if_nothing_was(self):
        self.file("kdeglobals", "[KDE]\nAnimationDurationFactor=fast\n[General]\nfont=Rubik\n")
        self.file("kcminputrc", "[Mouse]\ncursorSize=big\n")
        self.assertEqual((self.kept("motion.speed"), self.kept("pointer.size"), self.kept("fonts.size")), (1, 24, 10))

    def test_how_loud(self):
        for text, v in (("", 100), ('Output/Audio:media.role:Notification={"volume":1.0, "channelVolumes":[0.125, 0.125], "mute":false}', 50),
                        ('Output/Audio:media.role:Notification={"volume":1.0, "mute":true}', 0)):
            f = self.home / kdekeys.Loud.FILE
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text)
            self.assertEqual(self.kept("sounds.volume"), v)

    def test_a_step_from_before_leaves_them(self):
        """A step or a look that was kept before these were settings doesn't bring any default along."""
        self.put("fonts.ui", "Rubik")
        old = [e for e in options.snapshot() if not e[0].startswith(("fonts.", "files."))]
        self.assertEqual(options.back_to(old).changes, [])

    def test_the_desktops_files(self):
        with mock.patch.object(kdekeys.Folder, "_screens", lambda s: {0: "Q", 1: "L"}):
            store = options.STORES["files"]
            self.assertEqual(store.load()["Q"], {"files.show": True, "files.size": 3, "files.order": "hand", "files.across": "rows",
                                                 "files.gap": "normal", "files.names": True, "files.locked": False})
            store.put([options.Change(options.find("files.show"), "L", True, False), options.Change(options.find("files.order"), "L", "hand", "newest")])
            self.assertEqual((self.desks[1]["filterMode"], self.desks[1]["sortMode"], self.desks[0]["filterMode"]), (2, 4, 0))
            self.assertFalse(store.load()["L"]["files.show"])
            said = json.loads((util.STATE / kdekeys.MIRROR).read_text())
            self.assertEqual((said["screens"]["L"]["files.order"], said["fonts.ui"]), ("newest", "Noto Sans"))

    def test_the_window_switcher(self):
        self.assertEqual((self.kept("switcher.shows"), self.kept("switcher.all")), ("kde", True))
        self.assertTrue(kdekeys.first_switcher(dry=True))
        self.assertEqual(self.file("kwinrc"), {})
        self.assertTrue(kdekeys.first_switcher())
        self.assertFalse(kdekeys.first_switcher())              # (theirs from here on)
        self.assertEqual(self.file("kwinrc")[("TabBox",)]["LayoutName"], "atom_cards")
        self.put("switcher.shows", "names")
        self.assertEqual((self.kept("switcher.shows"), self.file("kwinrc")[("TabBox",)]["LayoutName"]), ("names", "atom_names"))
        self.put("switcher.shows", "kde")
        self.assertEqual(self.file("kwinrc")[("TabBox",)]["LayoutName"], "thumbnail_grid")
        self.file("kwinrc", "[TabBox]\nLayoutName=big_icons\n")
        self.put("switcher.shows", "kde")                       # (which of KDE's: theirs to say)
        self.assertEqual(self.file("kwinrc")[("TabBox",)]["LayoutName"], "big_icons")
        self.put("switcher.all", False)
        self.assertEqual((self.kept("switcher.all"), self.file("kwinrc")[("TabBox",)]["MultiScreenMode"]), (False, "1"))

    def test_the_panels_own(self):
        self.assertEqual([self.kept(p) for p in ("osd.on", "notices.stay", "clipboard.keeps", "clipboard.pictures")], [True, 6, 20, False])
        for path, v, file, group, key, raw in (("osd.on", False, "plasmarc", "OSD", "Enabled", "false"),
                                               ("notices.stay", 8, "plasmanotifyrc", "Notifications", "PopupTimeout", "8000"),
                                               ("clipboard.keeps", 50, "klipperrc", "General", "MaxClipItems", "50"),
                                               ("clipboard.pictures", True, "klipperrc", "General", "SaveImages", "true")):
            self.put(path, v)
            self.assertEqual((self.kept(path), self.file(file)[(group,)][key]), (v, raw), path)
        self.file("plasmanotifyrc", "[Notifications]\nPopupTimeout=60000\n")
        self.assertEqual(self.kept("notices.stay"), 20)

    def test_running_programs_are_told_once(self):
        with mock.patch.object(apps, "dress_terminals", lambda: self.told.append("terminals")):
            options.change({"fonts.ui": options.get("fonts.ui"), "motion.speed": 1.5})
            self.assertEqual(self.told, ["kwin"])


class Colours(unittest.TestCase):
    def test_an_app_that_doesnt_follow_keeps_the_colours_it_had(self):
        with tempfile.TemporaryDirectory() as t, mock.patch.object(apps, "OWN", Path(t) / "own.json"), \
                mock.patch.object(options, "get", lambda path: path != "apps.btop"):
            self.assertEqual(apps.worn_by("btop", {"primary": "red"}), {"primary": "red"})
            self.assertEqual(apps.worn_by("btop", {"primary": "blue"}), {"primary": "red"})
            self.assertEqual(apps.worn_by("editor", {"primary": "blue"}), {"primary": "blue"})


class Installed(unittest.TestCase):
    def setUp(self):
        self.t = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(mock.patch.dict("os.environ", {"XDG_DATA_HOME": str(self.t / "home"), "XDG_DATA_DIRS": str(self.t / "share")}))
        for f in (sounds._set, pointers._themes, pointers.names):
            f.cache_clear()
            self.addCleanup(f.cache_clear)

    def sound_set(self, sid, names, more=""):
        d = self.t / "share/sounds" / sid
        (d / "stereo").mkdir(parents=True)
        (d / "index.theme").write_text(f"[Sound Theme]\nName={sid.title()}\nDirectories=stereo\n{more}")
        for n in names:
            (d / "stereo" / f"{n}.oga").touch()

    def test_a_sound_is_looked_for_as_kde_does(self):
        self.sound_set("ocean", ["dialog-error"])
        self.sound_set("freedesktop", ["camera-shutter", "bell"])
        self.sound_set("mine", ["bell"], "Inherits=ocean\n")
        self.assertEqual(sounds.installed(), {"freedesktop": "Freedesktop", "mine": "Mine", "ocean": "Ocean"})
        whose = lambda name, sid: (f := sounds.file(name, sid)) and (f.parent.parent.name, f.stem)
        self.assertEqual(whose("bell", "mine"), ("mine", "bell"))
        self.assertEqual(whose("dialog-error-serious", "mine"), ("ocean", "dialog-error"))
        self.assertEqual(whose("camera-shutter", "mine"), ("freedesktop", "camera-shutter"))
        self.assertIsNone(whose("nothing", "mine"))

    def test_atoms_own_moments(self):
        said = []
        with mock.patch.object(sounds, "play", lambda what: said.append(what) or True), mock.patch.object(util, "CONFIG", self.t):
            on = lambda **s: mock.patch.object(options, "get", lambda path, cfg=None: s.get(path.partition(".")[2], False))
            with on(on=True, notice=True):
                self.assertTrue(sounds.moment("notice"))
                self.assertTrue(sounds.moment("notice", "mail", "new"))
                (self.t / "mail.notifyrc").write_text("[Event/new]\nAction=Popup|Sound\n")
                self.assertFalse(sounds.moment("notice", "mail", "new"), "it makes its own")
                self.assertFalse(sounds.moment("done"), "switched off")
            with on(on=False, notice=True):
                self.assertFalse(sounds.moment("notice"), "all of them off")
        self.assertEqual(said, ["notice"] * 2)

    def test_the_pictures_of_a_pointer(self):
        import struct
        d = self.t / "share/icons/Tiny/cursors"
        d.mkdir(parents=True)
        # (drawn in the middle of its canvas, with room for a shadow round it; it points with its own corner)
        picture = lambda n, colour: struct.pack("<9I", 36, 0xfffd0002, n, 1, n, n, n // 4, n // 4, 0) + b"".join(bytes(colour) if n // 4 <= x < n - n // 4 and n // 4 <= y < n - n // 4 else bytes(4) for y in range(n) for x in range(n))
        a, b = picture(4, (0, 0, 255, 255)), picture(8, (255, 0, 0, 255))
        at = 16 + 24
        (d / "left_ptr").write_bytes(b"Xcur" + struct.pack("<3I", 16, 0x10000, 2) + struct.pack("<6I", 0xfffd0002, 4, at, 0xfffd0002, 8, at + len(a)) + a + b)
        (d.parent / "index.theme").write_text('[Icon Theme]\nName="Tiny-One"\n')
        with mock.patch.object(pointers, "PICTURES", self.t / "pictures"), mock.patch("pathlib.Path.home", lambda: self.t / "nobody"):
            got = pointers.installed()
            self.assertEqual(pointers.installed(), got)                                         # (read once)
        self.assertEqual([(p["id"], p["name"], list(p["pictures"])) for p in got], [("Tiny", "Tiny One", ["arrow"])])
        from PIL import Image
        arrow = got[0]["pictures"]["arrow"]
        self.assertEqual([arrow[k] for k in "xywh"], [0, 0, 0.5, 0.5])                          # (of its size)
        im = Image.open(arrow["file"])
        self.assertEqual((im.size, im.getpixel((0, 0))), ((4, 4), (0, 0, 255, 255)))            # (the largest there is, blue, without the room round it)
        self.assertEqual(Image.open(arrow["large"]).size, (4 * pointers.LARGE,) * 2)

    def test_only_a_font_is_added(self):
        (self.t / "notes.txt").touch()
        with self.assertRaises(util.Refused):
            fonts.add(self.t / "notes.txt")


if __name__ == "__main__":
    unittest.main()
