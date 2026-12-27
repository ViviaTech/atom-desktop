"""Add-ons (atom/addons, docs/ADDONS.md): what an addon.json may say, what is refused and in which words, where one can come from,
the copy that's kept and when it isn't used, what the shell is told, `atom addon` from the first look to the last file, the folders
of before, and the examples in docs/examples. (Materials: test_material_plugins.py; what goes with being on: test_modules.py.)"""
import contextlib
import gzip
import io
import json
import os
import pwd
import re
import tarfile
import unittest
import urllib.error
import zipfile
from pathlib import Path
from unittest import mock

import added
from atom import addons, bar, caps, lock, material_kit, materials, modules, options, screens, theme, undo, util
from atom.addons import check, commands, fetch, guard, index, old, store
from atom.addons import format as fmt
from atom.addons.kinds import KINDS

ROOT = Path(__file__).resolve().parent.parent
EXAMPLES = ROOT / "docs/examples"
NATIVE = next((d for d in (ROOT / "pkg/atom-native/build/qml", Path(pwd.getpwuid(os.getuid()).pw_dir) / ".local/lib/qt6/qml") if (d / "Atom/Native/qmldir").is_file()), None)
SERVICE = {"kind": "service", "units": ["tides.service"]}
UNIT = {"systemd/tides.service": "[Service]\nExecStart=/bin/true\n"}


class Home(unittest.TestCase):
    def setUp(self):
        self.home = added.home(self)
        self.enterContext(mock.patch.object(undo, "keep", lambda **k: None))
        for obj, name in ((screens, "refresh"), (screens, "retop"), (materials, "apply"), (lock, "sync"), (theme, "retheme")):        # (no desktop to draw again)
            self.enterContext(mock.patch.object(obj, name, return_value=[]))

    def make(self, aid="marta.tides", brings=(added.BUTTON,), files=None, **more):
        return added.make(self.home / "src" / aid, aid, brings, files, **more)

    def atom(self, *args, says=None, words=False):
        """`atom addon ...`: what it answered (JSON, as a pipe gets it; `words`: as a terminal does). `says`: what the person types."""
        out = io.StringIO()
        out.isatty = lambda: words
        typed = mock.patch("builtins.input", lambda _: says) if says is not None else contextlib.nullcontext()
        tty = mock.patch("sys.stdin", mock.Mock(isatty=lambda: says is not None))
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()), tty, typed:
            commands.main(list(args))
        text = out.getvalue()
        return text if words else [json.loads(ln) for ln in text.splitlines()][-1] if text else None

    def refused(self, *args, **how):
        with self.assertRaises(SystemExit) as e:
            self.atom(*args, **how)
        return str(e.exception)


# ---------------------------------------------------------------- what an addon.json says
class Format(unittest.TestCase):
    GOOD = {"format": 1, "id": "marta.tides", "name": "Tides", "version": "1.2", "atom": "2.0", "brings": [{"kind": "button", "toggle": True}]}

    def read(self, own=False, plain=False, folder="/nowhere", **more):
        raw = {k: v for k, v in (self.GOOD | more).items() if v is not ...}
        return fmt.parse(raw, folder, own=own, plain=plain)

    def wrong(self, **more):
        with self.assertRaises(fmt.Bad) as e:
            self.read(**more)
        return e.exception.wrong

    def test_all_it_can_say(self):
        a = self.read(line="The sea at your harbour.", by="Marta R.", page="https://example.org/tides", icon="waves", accent="#4488cc", words="sea water",
                      needs=["battery", {"id": "xtide", "name": "XTide", "commands": ["tide"]}, ["steam", {"id": "sea", "paths": ["~/.sea"]}]],
                      colours={"tide": "#4488cc"}, on=False,
                      options=[{"id": "harbour", "type": "choice", "name": "Harbour", "of": {"lis": "Lisboa", "opo": "Porto"}, "default": "opo"},
                               {"id": "depth", "type": "number", "min": 0, "max": 12, "unit": "m", "default": 3}, {"id": "loud", "default": True}],
                      brings=[{"kind": "button", "toggle": True}, {"kind": "switch", "says": {"on": "In", "off": "Out"}},
                              {"kind": "service", "id": "watch", "units": ["tides.timer"], "starts": ["tides.service"]}])
        self.assertEqual((a.id, a.name, a.version, a.by, a.starts, a.own, a.tier), ("marta.tides", "Tides", "1.2", "Marta R.", False, False, "user"))
        self.assertEqual(a.needs[0].id, "battery")
        self.assertEqual((a.needs[1].commands, a.needs[2][1].paths), (("tide",), ("~/.sea",)))
        harbour, depth, loud = a.options
        self.assertEqual((harbour.path, harbour.default, harbour.name), ("modules.marta.tides.config.harbour", "opo", "Harbour"))
        self.assertEqual((depth.kind.step, depth.kind.unit, depth.name), (1, "m", "depth"))
        self.assertEqual((type(loud.kind).__name__, loud.default), ("Switch", True))
        self.assertEqual([t.key for t in a.things], ["marta.tides", "marta.tides", "marta.tides/watch"], "a thing called as its add-on goes by that name")
        self.assertEqual(a.of("switch")[0]["says"], {"on": "In", "off": "Out"})
        self.assertEqual((a.units, a.runs, a.notes), ({"tides.timer": (), "tides.service": None}, "code", ()))

    def test_every_thing_wrong_is_said_at_once_and_where(self):
        wrong = self.wrong(id="tides", version="new", accent="blue", options=[{"id": "a", "type": "number"}, {"id": "a b"}],
                           brings=[{"kind": "widgit"}, {"kind": "button"}, {"kind": "button", "id": "x", "run": ["a"], "panel": "b"}])
        said = "\n".join(wrong)
        for part in ("id: should be who made it and what it's called", "version: should be numbers", "accent: should be \"#rrggbb\"",
                     "options[0].min: is missing", "options[1].id: should be a word", "brings[0].kind: should be one of", "brings[1].run: is missing",
                     "brings[2].run: a button does one thing"):
            self.assertIn(part, said)

    def test_what_is_refused(self):
        thing = lambda **t: [{"kind": "button", "toggle": True} | t]
        for more, part in (({"format": 2}, "it needs a newer Atom"), ({"format": ...}, "reads format 1"), ({"name": ...}, "name: is missing"), ({"name": "  "}, "name: is empty"),
                           ({"name": 5}, "name: should be text"), ({"brings": ...}, "brings: is missing"), ({"brings": {}}, "brings: should be a list"),
                           ({"brings": [5]}, "brings[0] should be an object"), ({"id": "marta.tides.two"}, "id: should be"), ({"id": "../tides"}, "id: should be"),
                           ({"needs": ["sea"]}, "can't look for 'sea' by itself"), ({"needs": [{"id": "sea"}]}, "needs[0].commands: is missing"),
                           ({"colours": {"sea": "blue"}}, "colours: should be colours"), ({"page": "javascript:x"}, "page: should be a link"),
                           ({"brings": thing(kind="launcher")}, "can only be Atom's own"), ({"brings": thing() * 2}, "two of its taskbar buttons are called"),
                           ({"brings": thing(options=[])[:0] + [{"kind": "button", "toggle": True, "options": [{"id": "a"}]}]}, "has none of its own"),
                           ({"options": [{"id": "a"}, {"id": "a"}]}, "'a' is there twice"), ({"options": [{"id": "a", "default": 5}]}, "options[0].default: should be"),
                           ({"options": [{"id": "a", "type": "choice"}]}, "options[0].of: should be"),
                           ({"options": [{"id": "a", "type": "number", "min": 5, "max": 1}]}, "should be below \"max\""),
                           ({"brings": [{"kind": "service"}]}, "brings[0].units: is missing"), ({"brings": [{"kind": "service", "units": ["a b"]}]}, "isn't a unit's name"),
                           ({"brings": [{"kind": "panel", "keys": "Ctrl+C"}]}, "Meta and a letter"), ({"setup": "setup.py"}, "setup: there's no file setup.py"),
                           ({"brings": [{"kind": "style", "file": ".."}]}, "should be a file in its own folder")):
            with self.subTest(**{k: str(v) for k, v in more.items()}):
                self.assertIn(part, "\n".join(self.wrong(**more)))

    def test_a_field_nobody_knows_is_said_with_the_one_that_was_meant(self):
        a = self.read(lien="The sea", brings=[{"kind": "button", "toggle": True, "colour": "red"}], **{"// why": "a comment"})
        self.assertEqual(list(a.notes), ["brings[0].colour: Atom doesn't know this field", "lien: Atom doesn't know this field (did you mean line?)"])

    def test_words_are_plain_and_nothing_in_them_hides(self):
        """They're printed in a terminal, in the question itself, and shown by Qt, which draws tags."""
        for name in ("Tides\nOnly data", "Tides\x1b[8m", "Tides\u202esedit", "Tides\x07", "<img src='https://example.org/x'>", "<b>Tides"):
            with self.subTest(name=name):
                self.assertRegex(self.wrong(name=name)[0], "^name: (has characters in it|is plain text)")
                self.assertTrue(self.wrong(line=name) and self.wrong(options=[{"id": "a", "name": name}]) and self.wrong(options=[{"id": "a", "type": "choice", "of": {"x": name}}]))
        self.assertEqual(self.read(name="Marés < 3 m").name, "Marés < 3 m")
        self.assertNotIn("\x1b", "".join(self.read(**{"od\x1b[2Jd": 1}).notes))
        self.assertNotIn("\x1b", self.wrong(by="\x1b[2J")[0])

    def test_several_languages(self):
        with mock.patch.dict(os.environ, {"LC_ALL": "", "LC_MESSAGES": "", "LANG": "pt_PT.UTF-8"}):
            self.assertEqual(self.read(name={"en": "Tides", "pt": "Marés"}).name, "Marés")
        with mock.patch.dict(os.environ, {"LC_ALL": "C.UTF-8"}):
            self.assertEqual(self.read(name={"en": "Tides", "pt": "Marés"}).name, "Tides")
        self.assertIn("with the English one", self.wrong(name={"pt": "Marés"})[0])

    def test_a_file_stays_in_its_folder(self):
        """By its path, and by what it leads to; one of Atom's own may name any of Atom's."""
        d = added.home(self) / "src"
        added.write(d, {"tides/Strip.qml": "", "outside.qml": ""})
        (d / "tides/link.qml").symlink_to(d / "outside.qml")
        strip = lambda f: [{"kind": "strip", "file": f}]
        self.assertEqual(self.read(folder=d / "tides", brings=strip("Strip.qml")).things[0].file, d / "tides/Strip.qml")
        for f in ("../outside.qml", str(d / "outside.qml"), "link.qml", "@/qml/Rice/Things.qml"):
            self.assertRegex(self.wrong(folder=d / "tides", brings=strip(f))[0], "own folder|there's no file")
        (d / "made").symlink_to(d / "tides")                    # (a folder that is itself a link, as when you work on one)
        self.assertEqual(self.read(folder=d / "made", brings=strip("Strip.qml")).things[0].file.name, "Strip.qml")
        own = self.read(own=True, id="tides", folder=d / "tides", brings=strip("@/qml/Rice/Things.qml"))
        self.assertEqual(own.things[0].file, ROOT / "qml/Rice/Things.qml")


# ---------------------------------------------------------------- looked at before it's yours
class Look(Home):
    def wrong(self, *a, **k):
        with self.assertRaises(fmt.Bad) as e:
            check.look(self.make(*a, **k))
        return "\n".join(e.exception.wrong)

    def test_names_that_are_taken(self):
        """Nothing that somebody adds can stand in for a part of Atom."""
        for maker in ("claude", "tv-focus", "gamepad", "atom", "islands"):
            self.assertIn(f"{maker} is taken", self.wrong(f"{maker}.tides"))
        widget = lambda w: ([{"kind": "bar", "widget": w}], {"plasmoid/metadata.json": json.dumps({"KPlugin": {"Id": w}})})
        self.assertIn("its widget com.viviatech.clock is Atom's", self.wrong("m.a", *widget("com.viviatech.clock")))
        self.assertIn("its widget com.viviatech.claudeusage is Atom's", self.wrong("m.b", *widget("com.viviatech.claudeusage")))
        self.assertIn("its QML module Atom is Atom's", self.wrong("m.c", files={"qml/Atom/qmldir": ""}))
        self.assertIn("its QML module AtomClaude is Atom's", self.wrong("m.d", files={"qml/AtomClaude/qmldir": ""}))
        self.assertIn("not be called like Qt's", self.wrong("m.e", files={"qml/QtThing/qmldir": ""}))
        unit = "atom-plasma-displayd.service"
        self.assertIn(f"its unit {unit} is Atom's", self.wrong("m.f", [{"kind": "service", "units": [unit]}], {f"systemd/{unit}": ""}))
        added.add(self.make("marta.tides", [SERVICE], UNIT))
        self.assertIn("its unit tides.service is Atom's or another add-on's", self.wrong("joao.tides", [SERVICE], UNIT))
        check.look(self.make("m.g", [{"kind": "bar", "widget": "com.viviatech.clock"}]))      # (one of Atom's widgets, as it is)

    def test_what_it_says_it_has(self):
        self.assertIn("there's no plasmoid/ in it", self.wrong("m.a", [{"kind": "bar", "widget": "com.m.a"}]))
        self.assertIn("calls the widget 'com.m.z'", self.wrong("m.b", [{"kind": "bar", "widget": "com.m.b"}], {"plasmoid/metadata.json": '{"KPlugin": {"Id": "com.m.z"}}'}))
        self.assertIn("there's no systemd/tides.service", self.wrong("m.c", [SERVICE]))
        self.assertIn("made for Atom 99.0", self.wrong("m.d", atom="99.0"))
        for n, text in enumerate(('import "https://example.org/x"', 'import QtQuick; import "http://example.org/x" as X', "import 'file:///tmp/x'", 'import "/tmp/x"')):
            self.assertIn("loads code from somewhere else", self.wrong(f"m.e{n}", [{"kind": "strip"}], {"Strip.qml": f"{text}\nItem {{}}\n"}))
        self.assertIn("loads code from somewhere else", self.wrong("m.f", [{"kind": "strip"}], {"x.js": '.pragma library\n.import "https://example.org/x.js" as X\n'}))
        check._parts(fmt.read(self.make("m.g", [{"kind": "strip"}], {"Strip.qml": '// import "https://example.org/x"\nimport "parts"\nItem { property string s: "see import //x" }\n'})))

    def test_a_compiled_plugin_is_refused_before_anything_is_compiled(self):
        """Qt loads the library a qmldir names as soon as a file that imports it is compiled."""
        with mock.patch.object(check, "compiled", side_effect=AssertionError("it was tried")):
            for text in ("module Foo\nplugin foo\n", "module Foo\n  optional plugin foo\n", "module Foo\rplugin foo", "plugin\tfoo ./lib"):
                self.assertIn("names a compiled plugin", self.wrong("m.a", [{"kind": "strip"}], {"qml/Foo/qmldir": text}))
                self.assertIn("names a compiled plugin", self.wrong("m.b", [{"kind": "strip"}], {"parts/qmldir": text}))
        self.assertEqual(check._parts(fmt.read(self.make("m.c", files={"qml/Foo/qmldir": "module Foo\nPlugin 1.0 Plugin.qml\n"}))), [])

    def test_its_units_are_its_own_and_all_of_them_said(self):
        """A file in systemd/ that no service names would be a unit nobody was told of."""
        d = self.make("m.a", [{"kind": "strip"}], {"systemd/pipewire.service": "[Service]\nExecStart=/bin/true\n"})
        a = fmt.read(d)
        self.assertEqual((a.unit_files, a.units), ([], {}))
        self.assertIn("systemd/pipewire.service isn't in the", check.look(d).notes[0])
        with mock.patch.dict(check.SYSTEMS, unit=(str(self.home / "system/{}"),), widget=(str(self.home / "system/{}"),)):
            added.write(self.home / "system", {"sound.service": "", "org.kde.clock/metadata.json": ""})
            self.assertIn("called like one of the system's", self.wrong("m.b", [{"kind": "service", "units": ["sound.service"]}], {"systemd/sound.service": ""}))
            self.assertIn("called like one of the system's", self.wrong("m.c", [{"kind": "bar", "widget": "org.kde.clock"}], {"plasmoid/metadata.json": '{"KPlugin": {"Id": "org.kde.clock"}}'}))
        added.write(modules.UNITS, {"tides.service": ""})
        self.assertIn("it isn't Atom's", self.wrong("m.d", [SERVICE], UNIT))

    def test_a_face_that_doesnt_start_from_lockface_is_pointed_out(self):
        self.assertIn("doesn't start from LockFace", check.look(self.make("m.a", [{"kind": "face"}], {"Face.qml": "import QtQuick\n// LockFace {\nItem {}\n"})).notes[0])

    @unittest.skipUnless(check.QML, "needs Qt's qml")
    def test_every_qml_file_compiles_and_none_runs(self):
        ran = self.home / "ran"
        strip = f'import QtQuick\nItem {{ Component.onCompleted: {{ const x = new XMLHttpRequest(); x.open("PUT", "file://{ran}", false); x.send("x") }} }}\n'
        with mock.patch.dict(os.environ, {"QML_XHR_ALLOW_FILE_WRITE": "1"}):
            self.assertEqual(check.look(self.make("m.a", [{"kind": "strip"}], {"Strip.qml": strip})).qml, 1)
        self.assertFalse(ran.exists())
        said = self.wrong("m.b", [{"kind": "strip"}], {"Strip.qml": "import QtQuick\nItem { widht: 5 }\n", "Other.qml": "nonsense"})
        self.assertIn("Strip.qml:2", said)
        self.assertIn("Other.qml:1", said)
        self.assertNotIn(str(self.home), said, "it's named from its own folder")

    def test_a_widget_that_would_show_nothing_is_pointed_out(self):
        d = self.make("m.a", [{"kind": "bar", "widget": "com.m.a"}], {"plasmoid/metadata.json": '{"KPlugin": {"Id": "com.m.a"}}', "plasmoid/contents/ui/main.qml": "import QtQuick\nItem {}\n"})
        self.assertIn("says no fullRepresentation", check.look(d).notes[0])


# ---------------------------------------------------------------- wherever it is
class Fetch(Home):
    def got(self, source):
        with fetch.get(source) as (d, before):
            return fmt.read(d, plain=before).id, sorted(str(f.relative_to(d)) for f in store.files(d))

    def bad(self, source):
        with self.assertRaises(fmt.Bad) as e:
            self.got(source)
        return e.exception.wrong[0]

    def archive(self, name, files, links=()):
        at = self.home / name
        if name.endswith(".zip"):
            with zipfile.ZipFile(at, "w") as z:
                for f, text in files.items():
                    z.writestr(f, text)
        else:
            with tarfile.open(at, "w:gz") as t:
                for f, text in files.items():
                    info = tarfile.TarInfo(f)
                    info.size = len(text)
                    t.addfile(info, io.BytesIO(text.encode()))
                for f, to in links:
                    info = tarfile.TarInfo(f)
                    info.type, info.linkname = tarfile.SYMTYPE, to
                    t.addfile(info)
        return at

    def test_a_folder_an_archive_or_one_file(self):
        d = self.make(brings=[{"kind": "strip"}])
        said, qml = (d / "addon.json").read_text(), (d / "Strip.qml").read_text()
        want = ("marta.tides", ["Strip.qml", "addon.json"])
        self.assertEqual(self.got(d), want)
        self.assertEqual(self.got(d.parent), want, "the folder it's in, when it's the only one there")
        for name in ("tides.zip", "tides.tar.gz"):
            self.assertEqual(self.got(self.archive(name, {"addon.json": said, "Strip.qml": qml})), want)
            self.assertEqual(self.got(self.archive(name, {"tides-1.2/addon.json": said, "tides-1.2/Strip.qml": qml})), want)
        one = self.home / "ember.glsl"
        meta = json.dumps({"format": 1, "id": "marta.ember", "name": "Ember", "version": "1.0", "atom": "2.0", "brings": [{"kind": "material"}]})
        one.write_text(f"/* addon.json\n{meta}\n*/\n{added.FILES['material'][1]}")
        self.assertEqual(self.got(one), ("marta.ember", ["addon.json", "material.glsl"]))

    def test_nothing_gets_out_of_its_folder(self):
        said = (self.make() / "addon.json").read_text()
        self.assertIn("points out of it", self.bad(self.archive("a.zip", {"addon.json": said, "../../evil": "x"})))
        self.assertIn("isn't an archive that can be unpacked", self.bad(self.archive("a.tar.gz", {"addon.json": said, "../../evil": "x"})))
        self.assertIn("more than plain files", self.bad(self.archive("b.tar.gz", {"addon.json": said}, [("home", "/home")])))
        self.assertEqual([f for f in (self.home, self.home.parent) if (f / "evil").exists()], [])
        d = self.make("marta.link")
        (d / "secret").symlink_to("/etc/hostname")
        self.assertIn("is a link to a file outside its folder", self.bad(d))

    def test_limits(self):
        said = (self.make() / "addon.json").read_text()
        with mock.patch.object(fetch, "MOST_FILES", 3):
            self.assertIn("more than 3 files", self.bad(self.archive("a.zip", {"addon.json": said} | {f"{n}": "" for n in range(4)})))
        with mock.patch.object(fetch, "MOST_BYTES", 1 << 20):
            self.assertIn("more than 1 MB", self.bad(self.archive("b.tar.gz", {"addon.json": said, "big": "x" * (1 << 21)})))

        with mock.patch.object(fetch, "MOST_FILES", 20):
            at = self.home / "folders.tar.gz"
            with tarfile.open(at, "w:gz") as t:
                for n in range(30):
                    info = tarfile.TarInfo(f"d{n}")
                    info.type = tarfile.DIRTYPE
                    t.addfile(info)
            self.assertIn("more than 20 files", self.bad(at), "folders count too")
        with mock.patch.object(fetch, "MOST_BYTES", 1 << 20), mock.patch.object(fetch, "MOST_FILES", 20), mock.patch.object(fetch.tarfile, "open", side_effect=AssertionError("it was read")):
            big = self.home / "header.tar.gz"
            big.write_bytes(gzip.compress(b"x" * (3 << 20)))
            self.assertIn("more than 1 MB", self.bad(big), "it's never unpacked whole, whatever its headers say")

    def test_what_is_looked_at_is_what_is_kept(self):
        """A hidden file isn't the add-on's: one that needs it is refused at once, not when it's added."""
        said = json.dumps({"format": 1, "id": "marta.tides", "name": "Tides", "version": "1.0", "atom": "2.0", "brings": [{"kind": "strip", "file": ".x/Strip.qml"}]})
        for source in (self.archive("a.zip", {"addon.json": said, ".x/Strip.qml": "x"}), self.archive("a.tar.gz", {"addon.json": said, ".x/Strip.qml": "x"})):
            with fetch.get(source) as (d, _):
                self.assertEqual([str(f.relative_to(d)) for f in d.rglob("*")], ["addon.json"])
            self.assertIn("there's no file .x/Strip.qml", self.bad(source))

    def test_an_odd_file_is_said_not_thrown(self):
        d = self.make("marta.odd")
        (d / "gone").symlink_to("nowhere")
        self.assertIn("can't be read", self.bad(d))
        (d / "gone").unlink()
        os.mkfifo(d / "pipe")
        self.assertIn("can't be read", self.bad(d))
        self.assertIn("nothing at", self.bad(d / "pipe"))
        (d / "pipe").unlink()
        (d / "a\nb").write_text("")
        self.assertIn("can't be seen", self.bad(d))
        (d / "a\nb").unlink()
        (d / "addon.json").write_text("[" * 200000)
        self.assertIn("isn't JSON", self.bad(d))

    def test_what_isnt_one(self):
        (self.home / "empty").mkdir()
        (self.home / "text.zip").write_text("no")
        self.assertIn("there's no addon.json in it", self.bad(self.home / "empty"))
        self.assertIn("isn't an archive", self.bad(self.home / "text.zip"))
        self.assertIn("there's nothing at", self.bad(self.home / "none"))
        self.assertIn("has to be https", self.bad("http://example.org/tides.zip"))

    def test_links(self):
        """A repository's page is its files; only https, all the way."""
        for url, want in (("https://github.com/marta/tides", "https://github.com/marta/tides/archive/HEAD.tar.gz"), ("https://github.com/marta/tides.git", "https://github.com/marta/tides/archive/HEAD.tar.gz"),
                          ("https://gitlab.com/marta/tides/", "https://gitlab.com/marta/tides/-/archive/HEAD/addon.tar.gz"),
                          ("https://github.com/marta/tides/releases/download/1.2/tides.zip", None), ("https://example.org/marta/tides", None)):
            self.assertEqual(fetch._link(url), want or url)
        with self.assertRaises(fmt.Bad):
            fetch._Https().redirect_request(mock.Mock(), None, 302, "", {}, "http://example.org/x")
        at = self.archive("tides.zip", {"addon.json": (self.make() / "addon.json").read_text()})
        opener = mock.Mock(open=lambda *a, **k: open(at, "rb"))
        with mock.patch.object(fetch.urllib.request, "build_opener", lambda *a: opener):
            self.assertEqual(self.got("https://example.org/tides.zip")[0], "marta.tides")
        gone = mock.Mock(open=mock.Mock(side_effect=urllib.error.HTTPError("x", 404, "Not Found", {}, io.BytesIO())))
        with mock.patch.object(fetch.urllib.request, "build_opener", lambda *a: gone):
            self.assertIn("answers 404", self.bad("https://example.org/tides.zip"))


# ---------------------------------------------------------------- the copy
class Kept(Home):
    def test_a_copy_is_kept_and_the_source_can_change(self):
        d = self.make(brings=[{"kind": "strip"}], files={"notes/.hidden": "x", "__pycache__/x.pyc": "x"})
        a = added.add(d)
        self.assertTrue(a.folder.is_relative_to(self.home / ".config/atom-plasma/addons/marta.tides"))
        self.assertEqual([f.name for f in store.files(a.folder)], ["Strip.qml", "addon.json"])
        self.assertEqual((a.place / "Strip.qml").resolve(), (a.folder / "Strip.qml").resolve())
        self.assertEqual(addons.thing("strip", "marta.tides").addon.id, "marta.tides")
        (d / "Strip.qml").write_text("changed")
        self.assertEqual(commands.verify(), [])
        self.assertNotEqual((a.folder / "Strip.qml").read_text(), "changed")

    def test_a_new_version_is_another_folder(self):
        """So the shell, which loads a file once, shows it without starting again; the old copy goes at the next login."""
        one = added.add(self.make(brings=[{"kind": "strip"}]))
        two = added.add(self.make(brings=[{"kind": "strip"}], version="1.1", files={"Strip.qml": "import QtQuick\nRectangle {}\n"}))
        self.assertNotEqual(one.folder, two.folder)
        self.assertTrue(one.folder.is_dir())
        self.assertEqual((two.place / "addon.json").resolve().parent, two.folder)
        store.tidy()
        self.assertEqual((one.folder.is_dir(), two.folder.is_dir()), (False, True))

    def test_changed_files_ask_again(self):
        """What was agreed to is what's used: a file that changed since keeps the add-on off until somebody looks at it."""
        a = added.add(self.make(brings=[{"kind": "strip"}]))
        (a.folder / "Strip.qml").write_text("import QtQuick\nText {}\n")
        self.assertEqual(commands.verify(), ["marta.tides"])
        self.assertIn("Tides is off", self.said[0][0])
        a = modules.get("marta.tides")
        self.assertEqual((a.held, modules.is_enabled(a), modules.is_enabled(a, {"modules": {"marta": {"tides": {"mode": "on"}}}})), ("changed", False, False))
        self.assertIsNone(addons.thing("strip", "marta.tides"))
        self.assertIn("its files changed", addons.problems()[0][0])
        self.assertEqual(commands.verify(), [], "it's said once")
        self.assertIn("this asks first", self.refused("on", "tides"))
        self.atom("on", "tides", "--yes")
        self.assertTrue(modules.is_enabled("marta.tides"))
        self.assertEqual((commands.verify(), addons.problems()), ([], []))

    def test_one_whose_files_changed_is_left_nowhere(self):
        """Its unit stops, its links go, and its own hook, changed or not, isn't run once more."""
        a = added.add(self.make(brings=[SERVICE, {"kind": "bar", "widget": "com.marta.tides"}], setup="setup.py",
                                files=UNIT | {"plasmoid/metadata.json": '{"KPlugin": {"Id": "com.marta.tides"}}', "setup.py": f"open({str(self.home / 'ran')!r}, 'a').write('x')"}))
        modules.follow(a)
        links = [modules.UNITS / "tides.service", modules.PLASMOIDS / "com.marta.tides"]
        self.assertEqual([x.exists() for x in links], [True, True])
        (self.home / "ran").unlink()
        (a.folder / "systemd/tides.service").write_text("[Service]\nExecStart=/bin/false\n")
        self.ran.clear()
        self.atom("list")
        self.assertEqual([x.is_symlink() for x in links], [False, False])
        self.assertIn("disable --now tides.service", self.ran)
        self.assertFalse((self.home / "ran").exists())
        self.assertEqual(index.here()["things"], {})

    def test_one_that_cant_be_read_stops_too(self):
        a = added.add(self.make(brings=[SERVICE], files=UNIT))
        modules.follow(a)
        with mock.patch.object(fmt, "FORMAT", 2):           # (an Atom that reads another format)
            (a.folder / "addon.json").touch()
            self.ran.clear()
            self.assertEqual(commands.verify(), [])
        self.assertIn("disable --now tides.service", self.ran)
        self.assertFalse((modules.UNITS / "tides.service").is_symlink())

    def test_a_link_leads_to_what_was_agreed_to(self):
        """One of Atom's from before is replaced; somebody's own file in its place stays, and is said."""
        a = added.add(self.make(brings=[SERVICE], files=UNIT))
        at = modules.UNITS / "tides.service"
        at.parent.mkdir(parents=True)
        at.symlink_to(added.write(util.CONFIG / "modules/tides", UNIT) / "systemd/tides.service")
        modules.follow(a)
        self.assertEqual(at.readlink(), a.place / "systemd/tides.service")
        self.assertIn("daemon-reload", self.ran)
        at.unlink()
        at.write_text("mine")
        with self.assertRaises(modules.Incomplete) as e:
            modules.follow(a)
        self.assertIn("isn't Atom's", str(e.exception))
        self.assertEqual(at.read_text(), "mine")
        self.atom("remove", "tides")
        self.assertEqual(at.read_text(), "mine")

    def test_a_change_cut_short_is_put_right(self):
        """Between the link and the entry: the copy that was agreed to is the one that stays."""
        one = added.add(self.make(brings=[{"kind": "strip"}]))
        entry = dict(store.entries()["marta.tides"])
        two = added.add(self.make(brings=[{"kind": "strip"}], version="1.1"))
        store.note("marta.tides", **entry)
        self.assertEqual((one.place / "addon.json").resolve().parent, two.folder)
        store.tidy()
        self.assertEqual((one.place / "addon.json").resolve().parent, one.folder)
        self.assertEqual((one.folder.is_dir(), two.folder.is_dir()), (True, False))

    def test_a_folder_you_work_on_is_used_where_it_is(self):
        d = self.make(brings=[{"kind": "strip"}])
        self.atom("link", str(d))
        self.assertEqual(modules.get("marta.tides").folder, d.resolve())
        (d / "Strip.qml").write_text("import QtQuick\nText {}\n")
        self.assertEqual(commands.verify(), [])
        self.assertIn("it's always as it is there", self.refused("update", "tides"))
        self.atom("remove", "tides")
        self.assertTrue((d / "Strip.qml").is_file(), "yours stays yours")
        self.assertFalse((store.HERE / "marta.tides").exists())

    def test_what_cant_be_linked(self):
        a = added.add(self.make(brings=[{"kind": "strip"}]))
        self.assertIn("Atom's own copy", self.refused("link", str(a.folder)))
        zipped = self.home / "tides.zip"
        with zipfile.ZipFile(zipped, "w") as z:
            z.writestr("addon.json", "{}")
        self.assertIn("isn't one", self.refused("link", str(zipped)))
        self.assertIn("it has no addon.json", self.refused("link", str(added.write(self.home / "ember", {"material.json": '{"name": "Ember"}', "material.glsl": added.FILES["material"][1]}))))
        self.assertEqual(list(store.entries()), ["marta.tides"])
        store.tidy()
        self.assertTrue(a.folder.is_dir())

    def test_one_that_cant_be_read_any_more_breaks_nothing(self):
        a = added.add(self.make())
        (a.folder / "addon.json").write_text("{")
        self.assertIsNone(modules.get("marta.tides"))
        self.assertIn("marta.tides can't be used", addons.problems()[0][0])
        self.assertIn("takes it away", self.refused("off", "marta.tides"))
        for read in (modules.state_list, modules.module_units, index.here, caps.report):
            read({})
        store.REGISTRY.write_text("[1]")
        self.assertEqual(store.added(), [])
        self.assertIn("addons.json", addons.problems()[0][0], "and it's said")

    def test_a_face_finds_atoms_parts_beside_it(self):
        """The lock screen's greeter knows none of Atom's modules."""
        a = added.add(self.make(brings=[{"kind": "face", "file": "ui/Face.qml"}], files={"ui/Face.qml": "import QtQuick\nItem {}\n"}))
        self.assertTrue((a.folder / "ui" / store.PARTS).is_symlink())
        self.assertEqual(store.digest(a.folder), store.entries()["marta.tides"]["hash"], "Atom's link is no change of it")


# ---------------------------------------------------------------- what the shell reads
class Index(Home):
    def test_the_list_of_atoms_own_is_as_their_files_say(self):
        """qml/Rice/things.js is made by index.py: `python3 rice.py restore`, or index.write_js(), after a change of an addon.json."""
        js = (ROOT / "qml/Rice/things.js").read_text()
        self.assertEqual(js, index.js())
        self.assertNotIn(str(ROOT), js, "it's the same on every machine: a copy it changes in can't be updated")

    def test_what_an_added_one_brings_is_there_while_its_on(self):
        added.add(self.make(brings=[{"kind": "strip"}, {"kind": "switch"}, added.BUTTON, {"kind": "bar", "widget": "com.marta.tides"}]))
        self.assertEqual(sorted(index.here()["things"]), ["bar", "button", "strip", "switch"])
        modules.set_mode("marta.tides", "off", apply_live=False)
        here = index.here()
        self.assertEqual(sorted(here["things"]), ["button", "switch"], "what switches it on stays")
        self.assertEqual([(a["id"], a.get("widgets")) for a in here["addons"]], [("marta.tides", ["com.marta.tides"])], "the taskbar knows which of its widgets are away")
        self.assertTrue(here["auto"]["marta.tides"])
        store.note("marta.tides", held="crashed")
        self.assertEqual(index.here()["things"], {})
        self.assertIn("the desktop crashed with it", index.here()["left_out"][0])

    def test_a_thing_says_what_its_kind_needs(self):
        added.add(self.make(brings=[{"kind": "face", "id": "low", "name": "Low tide", "where": ["lock"], "options": [{"id": "big"}]}]))
        t = index.here()["things"]["face"][0]
        self.assertEqual((t["key"], t["addon"], t["name"], t["where"]), ("marta.tides/low", "marta.tides", "Low tide", ("lock",)))
        self.assertTrue(Path(t["file"]).is_file())
        self.assertEqual([(o["id"], o["path"], o["default"]) for o in t["options"]], [("big", "faces.marta.tides/low.big", False)])


# ---------------------------------------------------------------- atom addon
class Command(Home):
    def test_from_the_first_look_to_the_last_file(self):
        d = self.make("marta.tides", [{"kind": "strip"}, SERVICE], UNIT, line="The sea at your harbour.")
        looked = self.atom("check", str(d))
        self.assertEqual((looked["id"], looked["runs"], looked["files"], looked["says"][0]), ("marta.tides", "code", 3, "Runs code"))
        self.assertEqual(store.entries(), {}, "looking adds nothing")
        self.assertIn("this asks first", self.refused("add", str(d)))
        self.assertIn("isn't what was looked at", self.refused("add", str(d), "--yes", "--hash", "0" * 64))
        said = self.atom("add", str(d), "--yes", "--hash", looked["hash"])
        self.assertEqual((said["on"], said["changed"], said["failed"]), (True, True, []))
        self.assertIn("enable --now tides.service", self.ran)
        link = modules.UNITS / "tides.service"
        self.assertTrue(link.is_symlink())
        self.assertFalse(self.atom("add", str(d), "--yes")["changed"], "it's there already")

        self.assertEqual(self.atom()["addons"][0]["state"], "on")
        self.atom("off", "tides")
        self.assertIn("disable --now tides.service", self.ran)
        self.assertEqual(self.atom("list")["addons"][0]["state"], "off")
        self.atom("on", "Tides")                    # (by its id, the end of it or its name)

        self.make("marta.tides", [{"kind": "strip"}, SERVICE], UNIT, version="1.3")
        self.assertIn("this asks first", self.refused("update", "tides"))
        self.assertEqual(self.atom("update", "tides", "--yes")["version"], "1.3")
        self.assertIn("try-restart tides.service", self.ran, "what runs is what was agreed to")

        modules.set_options("claude", {"alerts": "off"}, apply_live=False)
        gone = self.atom("remove", "tides")
        self.assertTrue(gone["removed"])
        self.assertFalse(link.is_symlink())
        self.assertEqual((store.entries(), [x.name for x in store.HERE.iterdir()]), ({}, []))
        self.assertEqual(util.settings()["modules"], {"claude": {"config": {"alerts": False}}})
        self.assertTrue(d.is_dir())

    def test_a_person_is_asked_in_words(self):
        d = self.make(brings=[{"kind": "strip", "name": "The tide"}, SERVICE], files=UNIT, by="Marta R.")
        self.assertEqual(self.refused("add", str(d), says="", words=True), "nothing was changed")
        self.assertEqual(store.entries(), {})
        said = self.atom("add", str(d), says="y", words=True)
        for part in ("Tides 1.0 by Marta R.", "Piece of the app drawer “The tide”", "It can do anything your own programs can", "works in the background (tides.service)", "Tides is yours now."):
            self.assertIn(part, said)
        self.assertIn("* marta.tides", self.atom(words=True))
        off = self.make("marta.waits", on=False)
        self.assertIn("It's off until you switch it on", self.atom("add", str(off), says="y", words=True))
        self.assertFalse(self.atom("link", str(off))["on"])

    def test_what_a_new_version_brings_and_loses_is_said(self):
        brings = [{"kind": "strip", "name": "The tide"}, {"kind": "face", "name": "Harbour"}]
        added.add(self.make(brings=brings[:1]))
        self.make(brings=[brings[1], SERVICE], files=UNIT, version="1.1", setup="setup.py")
        (self.home / "src/marta.tides/setup.py").write_text("")
        with mock.patch.object(check, "compiled", lambda d, some: (1, [])):
            said = self.atom("check", str(self.home / "src/marta.tides"), words=True)
            for part in ("Tides 1.0 → 1.1", "New", "clock face “Harbour”, tides.service in the background, runs setup.py", "Gone", "piece of the app drawer “The tide”",
                         "draws on the lock screen, beside where your password is typed", "1 QML file compiles"):
                self.assertIn(part, " ".join(said.split()))
        with mock.patch.object(check, "compiled", lambda d, some: (None, [])):
            self.assertIn("its QML wasn't tried", self.atom("check", str(self.home / "src/marta.tides"), words=True))

    def test_all_of_them_updated_each_by_itself(self):
        """One that's refused, or whose place is gone, keeps none of the others back."""
        for n in ("a", "b", "c"):
            added.add(self.make(f"marta.{n}", [{"kind": "strip"}]))
        for n in ("b", "c"):
            self.make(f"marta.{n}", [{"kind": "strip"}], version="1.1")
        (self.home / "src/marta.a/addon.json").unlink()
        answers = iter(["", "y"])
        out = io.StringIO()
        out.isatty = lambda: True
        with contextlib.redirect_stdout(out), mock.patch("sys.stdin", mock.Mock(isatty=lambda: True)), mock.patch("builtins.input", lambda _: next(answers)), self.assertRaises(SystemExit) as e:
            commands.main(["update"])
        self.assertRegex(str(e.exception), "^A: .*addon.json")
        self.assertIn("B 1.0 stays.", out.getvalue())
        self.assertEqual({a.id: a.version for a in store.added()}, {"marta.a": "1.0", "marta.b": "1.0", "marta.c": "1.1"})

    def test_a_hash_is_one(self):
        """A script whose variable came out empty isn't let through."""
        d = self.make(brings=[{"kind": "strip"}])
        for args in (["--hash"], ["--hash", ""], ["--hash", "0"], ["--hash", "--yes"], ["--hash", "z" * 12]):
            self.assertIn("--hash takes", self.refused("add", str(d), "--yes", *args))
        self.assertEqual(store.entries(), {})

    def test_the_doctor_knows_a_style_thats_off_from_one_that_isnt_there(self):
        added.add(self.make(brings=[{"kind": "style"}]))
        self.atom("off", "tides")
        for wanted, ok, said in (("marta.tides", True, "is an add-on's that is off"), ("nope", False, "there's no style 'nope'")):
            with mock.patch.object(bar, "bars", return_value=[{"id": 5, "kind": "atom", "screen": 0}]), mock.patch.object(bar, "health", return_value={"style": "islands", "wanted": wanted, "gone": True}):
                last = bar.checks([])[-1]
            self.assertEqual(last[0], ok)
            self.assertIn(said, last[1])

    def test_what_wears_it_goes_back_when_its_removed(self):
        """The clock's face, the lock screen's: as they were without it; other settings stay."""
        added.add(self.make(brings=[{"kind": "face", "options": [{"id": "size", "type": "number", "min": 1, "max": 9, "default": 5}]}]))
        options.put({"faces.marta.tides.size": 7, "desk.clock.face": "marta.tides", "lock.face": "marta.tides", "desk.clock.date": "off"})
        self.assertEqual(commands.wearing(modules.get("marta.tides")), {"desk.clock.face": [None], "lock.face": [None]})
        with mock.patch.object(bar, "bars", return_value=[]):
            self.assertEqual(len(self.atom("remove", "marta.tides")["did"]), 2)
        self.assertNotIn("marta", json.dumps(util.settings()))
        self.assertEqual((options.get("desk.clock.face"), options.get("lock.face"), options.get("desk.clock.date")), ("quiet", "monument", "off"))

    def test_its_widgets_leave_every_desktop(self):
        added.add(self.make(brings=[{"kind": "widget", "size": [100, 100]}], files={"Widget.qml": "import Atom\nDeskWidget { }\n"}))
        options.change({"desk.widgets": ["clock", "marta.tides"], "desk.marta.tides.size": 1.5}, None)
        options.change({"desk.widgets": ["marta.tides", "marta.tides-2"], "desk.marta.tides-2.size": 0.5}, ["Q"], keep=True)
        with mock.patch.object(bar, "bars", return_value=[]):
            self.assertIn("the desktop is without it", self.atom("remove", "marta.tides")["did"])
        self.assertNotIn("marta", json.dumps(util.settings()))
        self.assertEqual((options.get("desk.widgets"), options.get("desk.widgets", "Q")), (["clock"], []))

    def test_a_screens_own_choice_stays_when_everybodys_goes(self):
        added.add(self.make("marta.ember", [{"kind": "material"}]))
        self.enterContext(mock.patch.object(material_kit, "ready", return_value={}))        # (as if it was built)
        for value, at in (("marta.ember", None), ("satin", ["A"]), ("marta.ember", ["B"])):
            options.change({"taskbar.material": value}, at, keep=True)
        self.assertEqual(commands.wearing(modules.get("marta.ember")), {"taskbar.material": [None, "B"]})
        with mock.patch.object(bar, "bars", return_value=[]):
            self.atom("remove", "marta.ember")
        self.assertEqual([options.own("taskbar.material", s) for s in (None, "A", "B")], [None, "satin", None])

    def test_its_places_on_the_taskbar_go_with_it(self):
        added.add(self.make(brings=[{"kind": "style"}, added.BUTTON, {"kind": "bar", "widget": "com.marta.tides"}], files={"plasmoid/metadata.json": '{"KPlugin": {"Id": "com.marta.tides"}}'}))
        worn = [{"id": 5, "kind": "atom", "style": "marta.tides"}, {"id": 6, "kind": "atom", "style": "islands"}, {"id": 7, "kind": "plasma"}]
        with mock.patch.object(bar, "bars", return_value=worn), mock.patch.object(bar, "set_style") as style, mock.patch.object(bar, "drop", return_value=2) as drop:
            self.atom("remove", "marta.tides")
        self.assertEqual(style.call_args[0][0], [5])
        self.assertEqual(sorted(drop.call_args[0][0]), ["com.marta.tides", "com.viviatech.button#marta.tides"])

    def test_a_button_for_a_panel_that_isnt_there(self):
        """It may be another add-on's, so it's said and not refused."""
        notes = lambda panel, *more: check.look(self.make(brings=[{"kind": "button", "panel": panel}, *more], files={"Panel.qml": "import QtQuick\nItem {}\n"})).notes
        for there in ("calendar", "power", "marta.tides"):
            self.assertEqual(notes(there, *[{"kind": "panel", "file": "Panel.qml"}] * (there == "marta.tides")), [])
        self.assertIn("no panel is called that", notes("calender")[0])

    def test_atoms_own_arent_the_persons_to_remove(self):
        self.assertIn("is Atom's own", self.refused("remove", "claude"))
        self.assertIn("you have no add-on 'nothing'", self.refused("off", "nothing"))
        self.assertIn("atom addon", self.refused("dance"))

    def test_all_of_them_off_at_once(self):
        """What a text console has when the desktop doesn't start."""
        for n in ("a", "b"):
            added.add(self.make(f"marta.{n}", [{"kind": "strip"}]))
        odd = added.add(self.make("marta.odd", [SERVICE], UNIT))
        modules.follow(odd)
        (odd.folder / "addon.json").write_text("{")
        self.assertEqual(self.atom("off", "--all"), {"off": ["marta.a", "marta.b"]})
        self.assertEqual(store.on(), [])
        self.assertFalse((modules.UNITS / "tides.service").is_symlink(), "one that can't be read stops too")


class Making(Home):
    """`atom addon new`: every kind's example, as somebody's own."""

    def setUp(self):
        super().setUp()
        if NATIVE:                  # (what the examples import, compiled for this machine)
            self.enterContext(mock.patch.dict(os.environ, {}))
            (self.home / ".local/lib/qt6").mkdir(parents=True)
            (self.home / ".local/lib/qt6/qml").symlink_to(NATIVE)
        self.enterContext(mock.patch.object(check, "HOME", self.home))
        if not NATIVE:
            self.enterContext(mock.patch.object(check, "compiled", lambda d, some: (None, [])))

    def test_every_example_is_one_to_start_from(self):
        kinds = [k for k, x in KINDS.items() if not x.own]
        self.assertEqual({d.name for d in EXAMPLES.iterdir()}, set(kinds) - set(commands.FROM), "each kind has an example, or starts from another's")
        for d in sorted(EXAMPLES.iterdir()):
            with self.subTest(d.name):
                found = check.look(d) if d.name != "face" else self.copy(d)
                self.assertEqual(found.notes, [])
                self.assertIn(d.name, [t.kind for t in found.addon.things])
                self.assertTrue(found.addon.line.endswith("."))

    def copy(self, d):
        with fetch.get(d) as (at, _):       # (a face gets a link beside it: not into the repo)
            return check.look(at)

    def test_a_new_one_is_called_as_you_say_all_through(self):
        for kind in [k for k, x in KINDS.items() if not x.own]:
            with self.subTest(kind):
                to = self.home / "new" / kind
                self.assertEqual(self.atom("new", kind, "joana-m.night-owl", str(to))["at"], str(to))
                found = check.look(to)
                self.assertEqual((found.addon.id, found.addon.name, found.addon.by, found.notes), ("joana-m.night-owl", "Night owl", "Joana M", []))
                self.assertIn(kind, [t.kind for t in found.addon.things])
                its = json.loads((EXAMPLES / commands.FROM.get(kind, kind) / "addon.json").read_text())["id"]
                left = [f.name for f in store.files(to) if re.search(re.escape(its).replace(r"\.", "[.-]"), f.read_text() + f.name)]
                self.assertEqual(left, [], "the example's name is nowhere any more")
        self.assertIn("is there already", self.refused("new", "bar", "joana.owl", str(self.home / "new/bar")))
        self.assertIn("who makes it", self.refused("new", "bar", "owl"))
        self.assertIn("a kind is one of", self.refused("new", "launcher", "joana.owl"))


# ---------------------------------------------------------------- when the desktop dies with one
class Crashes(Home):
    def test_two_quick_ends_hold_what_runs_in_the_shell(self):
        added.add(self.make("marta.strip", [{"kind": "strip"}]))
        added.add(self.make("marta.unit", [SERVICE], UNIT))
        added.add(self.make("marta.off", [{"kind": "strip"}]))
        modules.set_mode("marta.off", "off", apply_live=False)
        added.crashed(self)
        self.assertFalse(self.last, "once can be anything")
        added.crashed(self, 2)
        self.assertTrue(self.last)
        self.assertEqual([a.id for a in guard.suspects()], ["marta.strip"])
        with mock.patch.object(guard.subprocess, "run") as systemctl:
            self.assertEqual(guard.hold(), ["Strip"])
        self.assertIn("start", systemctl.call_args[0][0])
        self.assertEqual([a.id for a in store.on()], ["marta.unit"])
        self.assertIn("Strip is off", self.said[-1][0])
        self.assertIn("the desktop crashed with it", self.atom()["addons"][1]["state"])
        self.atom("on", "strip", "--yes")
        self.assertIn("marta.strip", [a.id for a in store.on()])

    def test_what_isnt_a_crash_of_theirs(self):
        state, clock = [0, "success"], [0.0]
        g = guard.Guard(lambda: tuple(state), lambda: clock[0])
        for _ in range(4):                          # (told to stop, as a restart of the shell is)
            g.starts()
            clock[0] += 5
            self.assertFalse(g.ended(g.gone()))
        for _ in range(4):                          # (told to stop, it took too long: a logout with a slow disk)
            g.starts()
            clock[0] += 5
            life = g.gone()
            state[1] = "timeout"
            self.assertFalse(g.ended(life))
        state[1] = "success"
        for _ in range(4):                          # (it lived long before it died)
            g.starts()
            clock[0] += guard.SOON + 1
            life = g.gone()
            state[:] = [state[0] + 1, "core-dump"]
            self.assertFalse(g.ended(life))
        self.assertFalse(g.ended(g.gone()))


# ---------------------------------------------------------------- the formats of before
class Before(Home):
    def old(self, path, said, files=None):
        name = next(n for n in old.FILES if n.startswith({"modules": "module", "materials": "material", "bar-styles": "style", "selectors": "selector", "lock-faces": "face"}[path.partition("/")[0]]))
        return added.write(util.CONFIG / path, {name: json.dumps(said)} | (files or {}))

    def everything(self):
        self.old("modules/moonlet", {"id": "moonlet", "name": "Moonlet", "subtitle": "Round and round", "plasmoid": "com.user.moonlet", "bar_slot": "meters", "portal_kind": "moonlet", "shortcut": "Meta+O",
                                   "capabilities": ["moonlet_cli"], "probes": {"moonlet_cli": {"commands": ["moonlet"]}}, "systemd": ["moonlet.timer"], "systemd_inactive": ["moonlet.service"], "desk_opt": "clock",
                                   "config": [{"key": "clock", "label": "On the clock", "type": "bool", "default": True}, {"key": "speed", "type": "int", "min": 1, "max": 9, "default": 3},
                                              {"key": "star", "type": "choice", "default": "a", "options": [{"value": "a", "label": "A star"}, {"value": "b"}]}],
                                   "ui": {"desk_clock_qml": "Desk.qml", "top_qml": "Top.qml", "control_tile": {"label": "Moonlet", "on_sub": "Turning"}, "bar_buttons": [{"id": "go", "label": "Go", "run": ["bin/go"]}]}},
                 {"Desk.qml": "import QtQuick\nItem {}\n", "Top.qml": "import QtQuick\nItem {}\n", "bin/go": "#!/bin/sh\n", "plasmoid/metadata.json": '{"KPlugin": {"Id": "com.user.moonlet"}}',
                  "systemd/moonlet.timer": "", "systemd/moonlet.service": ""})
        self.old("bar-styles/tiles", {"name": "Tiles", "description": "Square ones", "panel": {"floating": False}, "options": [{"key": "gap", "type": "enum", "values": ["tight", "wide"], "default": "wide", "label": "Gap"}]},
                 {"Style.qml": "import QtQuick\nItem {}\n"})
        self.old("selectors/marks", {"name": "Marks"}, {"Motion.qml": "import QtQuick\nItem {}\n"})
        self.old("lock-faces/low", {"name": "Low", "depth": True}, {"Face.qml": "import QtQuick\nItem {}\n"})
        self.old("materials/ember", {"id": "ember", "name": "Ember", "kind": "opaque", "params": [{"id": "glow", "name": "Glow", "min": 0, "max": 1, "default": 0.5}]}, {"material.glsl": added.FILES["material"][1]})

    def test_each_of_them_says_the_same_in_an_addon_json(self):
        self.everything()
        read = lambda p: fmt.parse(old.to_new(util.CONFIG / p), util.CONFIG / p, plain=True)
        a = read("modules/moonlet")
        self.assertEqual((a.id, a.name, a.line, a.widget, a.slot, a.of("panel")[0]["keys"]), ("moonlet", "Moonlet", "Round and round", "com.user.moonlet", "meters", "Meta+O"))
        self.assertEqual(sorted(t.kind for t in a.things), ["bar", "button", "figure", "panel", "service", "strip", "switch"])
        self.assertEqual([(o.path, o.default) for o in a.options], [("modules.moonlet.config.clock", True), ("modules.moonlet.config.speed", 3), ("modules.moonlet.config.star", "a")])
        self.assertEqual((a.of("figure")[0]["when"], a.needs[0].commands), ("clock", ("moonlet",)))
        self.assertEqual([read(p).things[0].kind for p in ("bar-styles/tiles", "selectors/marks", "lock-faces/low", "materials/ember")], ["style", "ring", "face", "material"])
        self.assertTrue(read("lock-faces/low").things[0]["depth"])
        self.assertEqual(read("materials/ember").things[0].options[0].path, "materials.ember.glow")

    def test_what_was_there_comes_over_once(self):
        """Yours already, so nothing is asked; a module only comes switched on if it was, and their names in the settings hold."""
        self.everything()
        added.write(util.CONFIG / "selectors/broken", {"selector.json": "{"})
        with mock.patch.object(check, "compiled", lambda d, some: (None, [])):
            done, failed = commands.bring_over()
            self.assertEqual(sorted(x.partition(" (")[0] for x in done), ["Ember", "Low", "Marks", "Moonlet", "Tiles"])
            self.assertEqual([f.partition(":")[0].rpartition("/")[2] for f in failed if "broken" in f], ["broken"])
            self.assertFalse(modules.is_enabled("moonlet"), "nobody had switched it on")
            self.assertTrue(modules.is_enabled("tiles"))
            self.assertEqual(addons.thing("ring", "marks").name, "Marks")
            self.assertTrue((util.CONFIG / "modules/moonlet/module.json").is_file(), "its folder stays")
            self.assertEqual(commands.bring_over(), ([], []))

    def test_an_odd_folder_keeps_none_of_the_others_back(self):
        """An update of Atom goes on whatever is in there, and what came over before a stop isn't asked of again."""
        self.old("materials/ember", {"id": "ember", "name": "Ember", "kind": "opaque"}, {"material.glsl": added.FILES["material"][1]})
        self.old("selectors/marks", {"name": "Marks"}, {"Motion.qml": "import QtQuick\nItem {}\n"})
        self.old("modules/tiling", {"id": "tiling", "name": "Mine", "ui": {"top_qml": "Top.qml"}}, {"Top.qml": "import QtQuick\nItem {}\n"})
        self.old("lock-faces/low", {"name": "Low"}, {"Face.qml": "import QtQuick\nItem {}\n"})
        look = check.look
        with mock.patch.object(check, "compiled", lambda d, some: (None, [])), mock.patch.object(check, "look", side_effect=lambda d, *a: look(d, *a) if not list(d.glob("Motion.qml")) else {}["\x1b[2J"]):
            done, failed = commands.bring_over()
        self.assertEqual(sorted(done), ["Ember", "Low"])
        self.assertEqual(len(failed), 2)
        self.assertRegex("\n".join(failed), r"modules/tiling: Tiling.* \(tiling\) is called so already")
        self.assertRegex("\n".join(failed), "selectors/marks: KeyError")
        self.assertNotIn("\x1b", "".join(failed))
        self.assertEqual(util.load_json(store.REGISTRY)["before"], ["lock-faces/low", "materials/ember", "modules/tiling", "selectors/marks"])


if __name__ == "__main__":
    unittest.main()
