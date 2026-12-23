"""Golden tests for Atom's pure parts: what a wallpaper turns into (palette, terminals, apps, the
desk layout, the bar islands, the Plasma Style, ...) must not change by accident.

    python3 -m unittest discover -s tests          run them (from ~/.config/plasma-rice)
    RICE_UPDATE=1 python3 -m unittest discover -s tests
                                                   accept the current output as the new golden

The fixtures are thumbnails of one wallpaper per mood. Nothing here touches the desktop: no plasmashell,
no KWin, no files outside a temporary folder.
"""
import gzip
import hashlib
import json
import os
import tempfile
import time
import unittest
from pathlib import Path

import api

HERE = Path(__file__).resolve().parent
FIXTURES = sorted((HERE / "fixtures").glob("*.jpg"))
GOLDEN = HERE / "golden"
UPDATE = os.environ.get("RICE_UPDATE") == "1"
CFG = {"light_ui": True, "soft_tint": 0.6, "depth": 0.0}


def sha(text):
    return hashlib.sha256(text.encode() if isinstance(text, str) else text).hexdigest()


class Golden(unittest.TestCase):
    """Compares a value with tests/golden/<name>.json (RICE_UPDATE=1 rewrites it)."""

    def golden(self, name, value):
        f = GOLDEN / f"{name}.json"
        text = json.dumps(value, indent=1, sort_keys=True, ensure_ascii=False) + "\n"
        if UPDATE or not f.exists():
            GOLDEN.mkdir(exist_ok=True)
            f.write_text(text)
            return
        want = f.read_text()
        if text != want:
            self.fail(f"{name} changed from tests/golden/{name}.json (RICE_UPDATE=1 accepts it):\n"
                      + "\n".join(_diff(want, text)))


def _diff(a, b, n=12):
    import difflib
    return list(difflib.unified_diff(a.splitlines(), b.splitlines(), "golden", "now", lineterm="", n=1))[:n * 3]


_pal = {}


def palettes(fix):
    """Every variant a wallpaper is drawn in: its own mood (dark UI, then light UI on), and overrides."""
    if fix not in _pal:
        a = api.analyse(fix)
        _pal[fix] = {
            "analysis": a,
            "auto": api.build_v2(a, CFG),
            "dark_ui": api.build_v2(a, dict(CFG, light_ui=False)),
            "soft_default_tint": api.build_v2(a, {"light_ui": True}, {"mood": "soft"}),
            "override": api.build_v2(a, CFG, {"mood": "neon", "primary": "#ff3366", "intensity": 1.3}),
        }
    return _pal[fix]


class Palette(Golden):
    def test_palettes(self):
        for fix in FIXTURES:
            with self.subTest(fixture=fix.stem):
                self.golden(f"palette-{fix.stem}", palettes(fix))

    def test_fixture_moods(self):     # one fixture per mood, as named
        for fix in FIXTURES:
            self.assertEqual(api.mood_of(palettes(fix)["analysis"]), fix.stem.split("-")[0])

    def test_every_variant_has_the_keys_consumers_read(self):
        need = {"primary", "secondary", "tertiary", "on_primary", "background", "surface", "surface_lowest",
                "on_surface", "on_surface_variant", "muted", "outline", "outline_variant", "red", "green",
                "_mood", "_scheme", "_glow", "_edge"}
        for fix in FIXTURES:
            for name, p in palettes(fix).items():
                if name != "analysis":
                    self.assertLessEqual(need, set(p), f"{fix.stem}/{name}")

    def readable(self, p, what):
        """Every text colour stands 4.5:1 off everything it's drawn on."""
        surfaces = ("surface_lowest", "background", "surface", "surface_low", "surface_container", "surface_high")
        pairs = [(t, s) for t in ("on_surface", "on_surface_variant", "muted") for s in surfaces]
        pairs += [(f"on_{r}{c}", f"{r}{c}") for r in ("primary", "secondary", "tertiary") for c in ("", "_container")]
        for text, under in pairs:
            ratio = api.contrast(p[text], p[under])
            self.assertGreaterEqual(ratio, 4.5, f"{what}: {text} {p[text]} on {under} {p[under]} is {ratio:.2f}:1")

    def test_text_reads_in_every_mood(self):
        for fix in FIXTURES:
            a = palettes(fix)["analysis"]
            for mood in (None, *api.MOODS):
                for cfg in (CFG, dict(CFG, light_ui=False), dict(CFG, depth=0.04)):
                    p = api.build_v2(a, cfg, {"mood": mood} if mood else None)
                    self.readable(p, f"{fix.stem} as {mood or 'itself'}, light_ui {cfg['light_ui']}, depth {cfg['depth']}")

    def test_selected_text_reads_in_kde_apps(self):
        """KDE's apps draw a selection's two rows in the accent and its dim shade, with one text colour on both."""
        for fix in FIXTURES:
            for mood in (None, *api.MOODS):
                p = api.build_v2(palettes(fix)["analysis"], CFG, {"mood": mood} if mood else None)
                part = api.kde_scheme(p, "RiceA").split("[Colors:Selection]")[1].split("[")[0]
                sel = {k: "#%02x%02x%02x" % tuple(map(int, v.split(","))) for k, v in
                       (line.split("=") for line in part.split())}
                for row in ("BackgroundNormal", "BackgroundAlternate"):
                    self.assertGreaterEqual(api.contrast(sel["ForegroundNormal"], sel[row]), 4.5,
                                            f"{fix.stem} as {mood or 'itself'}: {sel['ForegroundNormal']} on {row}")

    def test_text_reads_on_any_accent_somebody_picks(self):
        a = palettes(FIXTURES[0])["analysis"]
        for mood in ("neon", "light"):
            for pick in [f"#{r:02x}{g:02x}{b:02x}" for r in range(0, 256, 51) for g in range(0, 256, 51)
                         for b in range(0, 256, 51)]:
                p = api.build_v2(a, CFG, {"mood": mood, "primary": pick, "tertiary": pick})
                self.assertEqual((p["primary"], p["tertiary"]), (pick, pick))      # their colour stays theirs
                self.readable(p, f"{mood}, the accent {pick}")

    def test_only_what_did_not_read_moved(self):
        """A colour that reads already stays as it is; one that didn't keeps its hue."""
        from atom import palette
        self.assertEqual(palette.reach("#c0caf5", ["#1a1b26"], True), "#c0caf5")
        moved = palette.reach("#565f89", ["#1a1b26"], True)
        self.assertLess(palette.hue_dist(palette.to_oklch(moved)[2], palette.to_oklch("#565f89")[2]), 3)
        self.assertTrue(4.5 <= api.contrast(moved, "#1a1b26") < 4.8, moved)
        self.assertIsNone(palette.reach("#808080", ["#777777"], True))             # not even white


class Apps(Golden):
    def test_terminals_and_apps(self):
        for fix in FIXTURES:
            p = palettes(fix)["dark_ui"]
            with self.subTest(fixture=fix.stem):
                self.golden(f"apps-{fix.stem}", {
                    "ansi": api.ansi(p),
                    "kde_scheme": api.kde_scheme(palettes(fix)["auto"], "RiceA"),
                    "konsole": api.konsole(p), "konsole_tabs": api.konsole_tabs(p), "alacritty": api.alacritty(p),
                    "btop": api.btop(p), "mangohud": api.mangohud(p),
                    "zen": [api.zen_chrome(p), api.zen_content(p), api.zen_userjs(p, "user_pref(\"a\", 1);\n")],
                    "vscode_sha": sha(json.dumps(api.vscode(p), sort_keys=True)),
                })

    def test_templates(self):
        p = palettes(FIXTURES[0])["dark_ui"]
        with tempfile.TemporaryDirectory() as d:
            api.render_templates(p, d)
            out = {f.name: f.read_text() for f in sorted(Path(d).iterdir())}
        self.assertTrue(out)
        for name, text in out.items():      # (comments may show the syntax itself)
            code = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))
            self.assertNotIn("{{", code, f"{name} has a placeholder left")
        self.golden("templates", out)
        ff = (api.ROOT / "templates/fastfetch.jsonc").read_text()
        self.golden("fastfetch", api.fill(ff, p, {"logo": "/x.png", "logo_type": "kitty", "logo_width": 20,
                                                   "accent3": p["teal"]}))


class Layout(Golden):
    def test_desk_layout(self):
        out = {}
        for fix in FIXTURES:
            for w, h in ((2560, 1440), (1536, 864)):
                L = {k: v for k, v in api.place(fix, w, h).items() if not k.startswith("_")}
                out[f"{fix.stem}@{w}x{h}"] = L
        self.golden("layout", out)

    def test_upper_left_quadrant_stays_clear(self):     # the user's rule
        for fix in FIXTURES:
            for w, h in ((2560, 1440), (1536, 864)):
                for box in ("clock", "media"):
                    b = api.place(fix, w, h)[box]
                    self.assertFalse(b["x"] < w / 2 and b["y"] < h / 2, f"{fix.stem} {box} {b}")

    def test_rim(self):
        self.golden("rim", {fix.stem: api.rim(str(fix), palettes(fix)["auto"]) for fix in FIXTURES})


class Screens(Golden):
    @staticmethod
    def screen(name, x, y, w, h, main=False):
        return {"name": name, "x": x, "y": y, "w": w, "h": h, "main": main}

    def test_media_screen(self):
        s = self.screen
        three = [s("eDP-1", 0, 191, 1536, 864), s("DP-3", 1536, 0, 2259, 1271), s("HDMI-A-1", 3795, 18, 2226, 1252, True)]
        self.assertEqual(api.media_screen(three, {}), "DP-3")                      # the biggest beside the main bar
        self.assertEqual(api.media_screen(three, {"desk_media": "eDP-1"}), "eDP-1")
        self.assertEqual(api.media_screen(three, {"desk_media": "gone"}), "DP-3")
        self.assertEqual(api.media_screen(three[:1], {}), "eDP-1")                  # the only screen
        self.assertEqual(api.media_screen([three[0], three[2]], {}), "eDP-1")       # with two, the other one
        self.assertEqual(api.media_screen([], {}), "")

    def test_top_bar_size(self):
        main = {"ui": 1.3, "comfort": 0.95}
        self.assertEqual(api.top_scale(main, {"ui": {"size": 1.3, "top": 1.05}}), round(1.3 * 1.05, 2))   # (before 1.1)
        self.assertEqual(api.top_scale(main, {"ui": {"size": 1.3}, "top": {"size": 1.45}}), 1.38)  # its own, on the standard
        self.assertEqual(api.top_scale({"ui": 2.0, "comfort": 1.0}, {"top": {"size": 1.2}}), 1.2)   # whatever the taskbar's
        self.assertEqual(api.top_size({"top": {"size": 9}}), 2.0)
        self.assertEqual(api.top_size({"top": {"size": "big"}}), 1.05)

    def test_theme_args(self):
        self.assertEqual(api.theme_args(["theme", "set", "--primary", "#AABBCC", "--mood", "auto", "--intensity", "9"]),
                         {"primary": "#aabbcc", "mood": "auto", "intensity": 1.5})
        for bad in (["--primary", "red"], ["--mood", "angry"], ["--intensity", "lots"]):
            with self.assertRaises(SystemExit):
                api.theme_args(bad)

    def test_unusable(self):
        self.assertEqual(api.unusable(FIXTURES[0]), "")
        with tempfile.TemporaryDirectory() as d:
            broken = Path(d) / "broken.jpg"
            broken.write_bytes(FIXTURES[0].read_bytes()[:3000])
            self.assertIn("can't be read", api.unusable(broken))
            other = Path(d) / "x.jxl"
            other.write_bytes(b"\xff\x0a")
            self.assertIn("supported", api.unusable(other))


class Chrome(Golden):
    def test_tokens_qml(self):
        self.golden("tokens-qml", api.tokens_qml())

    def test_bar_colours(self):
        # the Atom bar's colours (palette `_bar`, the styles read them) and the docked floor (`_floor`)
        out = {}
        for fix in FIXTURES:
            p = palettes(fix)["auto"]
            out[fix.stem] = {"bar": sha(json.dumps(api.bar_colors(p), sort_keys=True)),
                             "floor": sha(json.dumps(api.floor(p), sort_keys=True))}
        self.golden("bar-colours", out)

    def test_plasma_style(self):
        out = {}
        with tempfile.TemporaryDirectory() as d:
            for variant in ("dark", "light"):
                root = api.build_style(variant, d)
                out[variant] = {str(f.relative_to(root)): sha(gzip.decompress(f.read_bytes()) if f.suffix == ".svgz"
                                                              else f.read_bytes())       # (gzip stamps the time)
                                for f in sorted(root.rglob("*")) if f.is_file()}
        self.golden("plasma-style", out)

    def test_limine_header(self):
        conf = ("timeout: 5\n# CachyOS Limine theme\nterm_palette: 1;2\ncomment: hi\n\n/CachyOS\n"
                "    protocol: linux\n    path: boot():/vmlinuz#abc\n")
        block = ["# Rice Limine theme", "wallpaper: boot():/limine-rice.png", "# end Rice Limine theme"]
        out = api.limine_conf(conf, block)
        self.assertTrue(out.endswith(conf[conf.index("/CachyOS"):]), "the entries must stay byte-identical")
        self.golden("limine", out)

    def test_keyboard_colours(self):
        p = palettes(FIXTURES[0])["auto"]
        self.golden("rgb", {"vivid": [api.vivid(p[r]) for r in ("primary", "tertiary")],
                            "led": api.led(p["primary"]),
                            "frame": api.key_frame([p["primary"], p["tertiary"]], 2, 5)})


class UpdateCheck(Golden):
    """update-check.py's pure parts: what Claude must look up, what it's told, what the report and the
    notice say. UPS is a slice of a real CachyOS update list."""
    UPS = {
        "kwin": ("6.8.1-1.1", "6.8.1-2.1", "repo"),
        "linux-cachyos": ("7.2.11-1", "7.3.0-4", "repo"),
        "linux-cachyos-headers": ("7.2.11-1", "7.3.0-4", "repo"),
        "linux-cachyos-nvidia-open": ("7.2.11-1", "7.3.0-4", "repo"),
        "linux-cachyos-lts": ("6.18.40-1", "6.18.41-1", "repo"),
        "linux-firmware": ("1:20260916-1", "1:20261019-1", "repo"),
        "linux-firmware-nvidia": ("1:20260916-1", "1:20261019-1", "repo"),
        "linux-api-headers": ("6.19-1", "6.20-1", "repo"),
        "lib32-mesa": ("3:26.2.4-1", "3:26.2.5-1", "repo"),
        "mesa": ("3:26.2.4-1", "3:26.2.5-1", "repo"),
        "nss": ("3.131.1-1.1", "3.132-1.1", "repo"),
        "nss-mdns": ("0.15.1-1", "0.15.2-1", "repo"),
        "polkit-kde-agent": ("6.8.1-1", "6.8.2-1", "repo"),
        "webkit2gtk-4.1": ("2.54.1-1", "2.54.2-1", "repo"),
        "spotifast-bin": ("0.13.3-1", "0.14.2-1", "aur"),
    }
    HOLDS = {"spotifast-bin": {"skip": "0.14.1-1", "why": "segfaults in the NVIDIA EGL driver", "have": "0.13.3-1"}}

    def test_must_check(self):
        must = api.must_check(self.UPS, self.HOLDS)
        self.assertEqual([name for name, _ in must],
                         ["linux-firmware", "linux-cachyos-lts", "linux-cachyos", "mesa", "nss", "webkit2gtk-4.1",
                          "spotifast-bin"])
        self.golden("update-must-check", must)
        # a rebuild is never a must-check item, and a held package at its skipped version isn't either
        self.assertEqual(api.must_check({"kwin": self.UPS["kwin"], "spotifast-bin": ("0.13.3-1", "0.14.1-1", "aur")},
                                        self.HOLDS), [])

    def test_advisories(self):
        groups = [{"name": "AVG-1", "packages": ["linux"], "status": "Fixed", "fixed": "7.3.0-1", "severity": "High",
                   "type": "privilege escalation", "issues": ["CVE-2026-1"]},
                  {"name": "AVG-2", "packages": ["nss"], "status": "Fixed", "fixed": "3.131.1-1", "severity": "High",
                   "type": "x", "issues": []},                                  # already installed
                  {"name": "AVG-3", "packages": ["mesa"], "status": "Not affected", "fixed": "3:26.2.5-1",
                   "severity": "Low", "type": "x", "issues": []}]
        hits = api.advisories(groups, self.UPS)
        self.assertEqual([(h["package"], h["group"], h["severity"]) for h in hits],
                         [("linux-cachyos", "AVG-1", "High")])                    # Arch's linux covers CachyOS's
        self.assertTrue(api.update_check.advisory_line(hits[0]).startswith("- linux-cachyos: AVG-1"))

    def test_prompt(self):
        news = "- Arch, Sun, 19 Oct 2026: News (https://archlinux.org/news/x/)"
        full, must = api.update_prompt(self.UPS, sorted(self.UPS), self.HOLDS, "none", news, "2026-10-25")
        self.assertEqual(len(must), 7)
        daily, must = api.update_prompt(self.UPS, ["mesa", "lib32-mesa", "kwin"], self.HOLDS, "none", news, "2026-10-25")
        self.assertEqual([name for name, _ in must], ["mesa"])
        self.golden("update-prompt", {"full": full.splitlines(), "daily": daily.splitlines()})

    def claude_run(self, sign_in, refused=""):
        """What a stand-in for Claude Code is started with, given its sign-in file; it answers 401 to the token
        `refused`."""
        import tempfile
        from unittest import mock
        uc = api.update_check
        with tempfile.TemporaryDirectory() as d:
            fake, creds = Path(d) / "claude", Path(d) / "credentials.json"
            creds.write_text(json.dumps(sign_in))
            fake.write_text("#!/usr/bin/env python3\nimport json, os, sys\n"
                            "token, config = map(os.environ.get, ('CLAUDE_CODE_OAUTH_TOKEN', 'CLAUDE_CONFIG_DIR'))\n"
                            f"if token and token == {refused!r}:\n"
                            "    print(json.dumps({'type': 'result', 'is_error': True, 'api_error_status': 401}))\n"
                            "    sys.exit(1)\n"
                            "print(json.dumps({'type': 'result', 'structured_output': "
                            "{'args': sys.argv[1:], 'cwd': os.getcwd(), 'there': os.listdir(), 'token': token, "
                            "'config': config, 'configured': os.listdir(config) if config else None}}))\n")
            fake.chmod(0o755)
            env = {k: v for k, v in os.environ.items() if k not in ("CLAUDE_CODE_OAUTH_TOKEN", "CLAUDE_CONFIG_DIR")}
            with mock.patch.object(uc, "CLAUDE", fake), mock.patch.object(uc, "DIR", Path(d)), \
                    mock.patch.object(uc, "SIGN_IN", creds), mock.patch.dict(os.environ, env, clear=True):
                return uc.run_claude("hello", "sonnet", ["mesa"])[0]

    def test_claude_runs_with_a_configuration_of_its_own(self):
        """Claude Code puts the account of its configuration folder in the context: a run gets an empty one, and the
        sign-in by its token. With no token to last the run, or one that's refused, it signs in by itself."""
        def sign_in(hours):
            return {"claudeAiOauth": {"accessToken": "t0", "expiresAt": (time.time() + hours * 3600) * 1000}}
        run = self.claude_run(sign_in(5))
        self.assertEqual((run["token"], run["configured"]), ("t0", []))
        self.assertNotEqual(run["config"], run["cwd"])
        self.assertFalse(Path(run["config"]).exists())
        for what, run in (("expires during the run", self.claude_run(sign_in(0.4))),
                          ("refused", self.claude_run(sign_in(5), refused="t0")),
                          ("another kind of sign-in", self.claude_run({}))):
            self.assertEqual((run["token"], run["config"]), (None, None), what)

    def test_claude_starts_with_nothing_of_the_users(self):
        """It reads web pages, so no memory, settings, plugins or folder of the user's may be in its context."""
        uc = api.update_check
        run = self.claude_run({})
        for flag in ("--safe-mode", "--strict-mcp-config", "--disable-slash-commands", "--no-session-persistence"):
            self.assertIn(flag, run["args"])
        self.assertEqual(run["args"][run["args"].index("--setting-sources") + 1], "")
        self.assertEqual(run["args"][run["args"].index("--tools") + 1], "WebSearch,WebFetch")
        self.assertEqual(run["there"], [])
        self.assertFalse(Path(run["cwd"]).is_relative_to(Path.home()), run["cwd"])
        self.assertFalse(Path(run["cwd"]).exists())
        self.assertNotIn("memory", api.update_prompt(self.UPS, ["mesa"], {}, "none", "", "2026-10-25")[0])
        about = uc.machine("KWin froze once.")
        self.assertIn("Atom Desktop.\nFrom the user: KWin froze once.", about)
        self.assertNotIn(os.uname().nodename, about)

    def test_report(self):
        verdict = {"important": False, "report": "Nothing qualifies.",
                   "checked": [{"name": "mesa", "finding": "Bug fixes only.", "source": "https://docs.mesa3d.org/"},
                               {"name": "lib32-mesa", "finding": "Same release.", "source": "https://docs.mesa3d.org/"},
                               {"name": "nss", "finding": "Looked at the NSS release notes; none yet.", "source": ""}]}
        must = api.must_check({n: self.UPS[n] for n in ("mesa", "lib32-mesa", "nss")}, {})
        text = api.update_report("2026-10-25 20:00", "scheduled", self.UPS, ["lib32-mesa", "mesa", "nss"], verdict,
                                 must, ["search: mesa 26.2.5 release notes"])
        self.assertIn("## Must-check items with no source\n\n- nss ", text)
        self.assertNotIn("**lib32-mesa**", text)                                 # folded into mesa's entry
        self.golden("update-report", text.splitlines())

    def test_notice_keys(self):
        self.assertEqual(api.notice_keys("m", {"kwin": "6.8.1-2.1", "mesa": "3:26.2.5-1"}),
                         {"kwin=6.8.1", "mesa=3:26.2.5"})                       # a rebuild is no news
        self.assertTrue(next(iter(api.notice_keys("m", {}))).startswith("msg:"))
        self.assertEqual(api.notified({"notified": ["kwin=6.8.1-1.1", "nss=3.132", "msg:ab12"]}),
                         {"kwin=6.8.1", "nss=3.132", "msg:ab12"})
        uc = api.update_check
        self.assertEqual(uc.told_levels({"notified": ["kwin=6.8.1-1.1", "nss=3.132@urgent", "nss=3.132@recommended"]}),
                         {"kwin=6.8.1": "important", "nss=3.132": "urgent"})      # entries from before levels: important

    LOG = """[2026-11-04T20:09:20+0000] [PACMAN] Running 'pacman -Syu'
[2026-11-04T20:09:21+0000] [PACMAN] synchronizing package lists
[2026-11-04T20:09:22+0000] [PACMAN] starting full system upgrade
[2026-11-04T20:09:39+0000] [ALPM] upgraded linux-cachyos (7.3.0-4 -> 7.3.1-1)
[2026-11-05T10:00:00+0000] [PACMAN] Running 'pacman -U /tmp/x.pkg.tar.zst'
[2026-11-05T10:00:01+0000] [ALPM] upgraded darkly (0.5.40-1 -> 0.5.44-1)
[2026-11-17T15:08:08+0000] [PACMAN] synchronizing package lists
[2026-11-17T15:08:09+0000] [PACMAN] starting full system upgrade
[2026-11-17T15:09:33+0000] [ALPM] upgraded linux-cachyos (7.3.1-1 -> 7.3.4-1)
[2026-11-29T17:53:26+0000] [PACMAN] Running 'pacman -Syu npm'
[2026-11-29T17:53:27+0000] [PACMAN] synchronizing package lists
[2026-11-29T17:53:28+0000] [PACMAN] starting full system upgrade
[2026-11-29T18:01:00+0000] [PACMAN] Running 'pacman -S npm'
[2026-11-29T18:01:05+0000] [ALPM] installed semver (7.8.6-1)
[2026-11-29T18:01:06+0000] [ALPM] installed npm (12.2.3-1)
"""
    CFG = {"backlog_days": 10, "stale_days": 30, "backlog_count": 200}

    def test_backlog(self):
        uc = api.update_check
        last, partial = uc.history(self.LOG)
        self.assertEqual(last, uc._when("2026-11-17T15:08:09+0000"))            # a failed -Syu upgraded nothing
        self.assertEqual(partial, ["semver", "npm"])                             # an AUR -U before is no partial upgrade
        self.assertEqual(uc.history(self.LOG.rsplit("[2026-11-29T18:01:00", 1)[0])[1], [])
        day = 86400
        self.assertIsNone(uc.backlog_reason(last, [], 40, last + 5 * day, self.CFG))
        self.assertIsNone(uc.backlog_reason(last, partial, 0, last + 5 * day, self.CFG))
        levels = [uc.backlog_reason(last, p, n, last + d * day, self.CFG)["level"]
                  for p, n, d in (([], 40, 12), ([], 250, 2), (partial, 40, 2), ([], 40, 31))]
        self.assertEqual(levels, ["recommended", "recommended", "recommended", "important"])
        r = uc.backlog_reason(last, partial, 281, last + 12 * day, self.CFG)
        self.assertNotEqual(r["key"], uc.backlog_reason(last, partial, 281, last + 14 * day, self.CFG)["key"])  # weekly
        self.assertFalse(uc.settled(r, last))
        self.assertTrue(uc.settled(r, last + 13 * day))                          # a full update ran
        self.golden("update-backlog", r)

    def test_grade(self):
        uc = api.update_check
        ups = {n: self.UPS[n] for n in ("nss", "mesa", "webkit2gtk-4.1")}
        sec = lambda cve, pkg, sev, **kw: dict({"cve": cve, "package": pkg, "severity": sev, "exploited": False,
                                                "source": "https://example.org/advisory"}, **kw)
        v = {"level": "recommended", "message": "Mesa 26.2.5 fixes RADV hangs.", "packages": ["mesa"], "caveat": "",
             "security": [sec("CVE-2026-11111", "nss", "medium"),               # NVD says high: NVD wins
                          sec("cve-2026-22222", "webkit2gtk-4.1", "critical"),  # NVD doesn't know it: capped
                          sec("CVE-2026-1", "nss", "high"),                      # not a CVE id
                          sec("CVE-2026-33333", "firefox", "high"),              # not a waiting update
                          sec("CVE-2026-44444", "nss", "high", source="")]}     # no source
        nvd = {"CVE-2026-11111": {"found": True, "score": 8.1, "severity": "high", "kev": False},
               "CVE-2026-22222": {"found": False}}
        self.assertEqual([s["cve"] for s in uc.claimed_cves(v, ups)], ["CVE-2026-11111", "CVE-2026-22222"])
        g = uc.grade(v, ups, [], nvd)
        self.assertEqual((g["level"], [s["level"] for s in g["security"]]), ("urgent", ["urgent", "important"]))
        self.assertEqual(g["packages"], ["mesa", "nss", "webkit2gtk-4.1"])
        self.golden("update-grade", g)
        # urgent needs a security fix; an exploited hole is urgent whatever its score; the tracker sets a floor
        self.assertEqual(uc.grade({"level": "urgent", "message": "x", "packages": []}, ups, [], {})["level"], "important")
        kev = {"CVE-2026-55555": {"found": True, "score": 4.3, "severity": "medium", "kev": True}}
        self.assertEqual(uc.grade({"level": "none", "security": [sec("CVE-2026-55555", "nss", "medium")]},
                                  ups, [], kev)["level"], "urgent")
        hit = [{"package": "nss", "severity": "Medium", "group": "AVG-9", "type": "x", "fixed": "3.132-1",
                "upstream": "nss", "issues": []}]
        g = uc.grade({"level": "none", "message": "", "packages": []}, ups, hit, {})
        self.assertEqual((g["level"], g["packages"]), ("important", ["nss"]))
        self.assertTrue(g["message"].startswith("Security fixes waiting (Arch security tracker): nss"))
        self.assertEqual(uc.grade({"level": "none", "message": "", "packages": []}, ups, [], {})["message"], "")

    def test_notice_merge(self):
        uc = api.update_check
        legacy = {"id": 1, "title": "Important Cachy update!", "msg": "NSS 3.132 fixes holes.", "caveat": "",
                  "pkgs": {"nss": "3.132-1.1"}, "since": 1, "ack": 5}
        state = {"notified": ["nss=3.132"]}
        ups = self.UPS
        same = uc.verdict_reason({"level": "important", "message": "NSS again.", "packages": ["nss"]}, ups, 100)
        reasons, fresh = uc.merge(legacy, [same], state)
        self.assertEqual((len(reasons), fresh), (1, []))                         # already told at that level
        up = uc.verdict_reason({"level": "urgent", "message": "NSS: exploited.", "packages": ["nss", "mesa"]}, ups, 100)
        back = uc.backlog_reason(uc._when("2026-11-17T15:08:09+0000"), [], 281,
                                 uc._when("2026-11-29T20:00:00+0000"), self.CFG)
        reasons, fresh = uc.merge(legacy, [up, back], state)
        self.assertEqual([r["kind"] for r in fresh], ["verdict", "backlog"])
        self.assertEqual(len(reasons), 2)                                        # the old NSS reason is covered
        n = uc.build_notice(reasons, legacy, True, 200)
        self.assertEqual((n["level"], n["title"], n["ack"], n["msg"]), ("urgent", "URGENT Cachy update!", 0, "NSS: exploited."))
        self.assertEqual(len(n["more"]), 1)
        state["notified"] += [f"{k}@{r['level']}" for r in fresh for k in r["keys"]]
        self.assertEqual(uc.merge(n, [up, back], state)[1], [])                  # the next check repeats nothing
        self.assertEqual(uc.build_notice(reasons, n, False, 300)["ack"], n["ack"])
        self.assertIsNone(uc.build_notice([], n, False, 300))



class ClawdIntent(unittest.TestCase):
    """clawd-intent.py: what Claude's answer was about (Clawd's pose after it), from the answer and the
    tools its turn used."""
    EDIT, LOOK, RUN = ["Read", "Edit", "Bash"], ["WebSearch", "WebFetch", "Read"], ["Bash", "Bash"]

    def kind(self, text, tools=(), background=()):
        return api.answer_kind(text, list(tools), list(background))

    def test_running(self):
        self.assertEqual(self.kind("Started it.", self.RUN, [{"id": "b1"}]), "running")
        self.assertEqual(self.kind("The second dry run is going. It should take about a minute.", self.RUN), "running")
        self.assertNotEqual(self.kind("I've stopped the checks; nothing else is running.", self.RUN), "running")

    def test_question(self):
        self.assertEqual(self.kind("Two ways to go.\n\nWhich one do you want?"), "question")
        self.assertEqual(self.kind("It's ready, but I can't run sudo, so please run this in your own terminal:"), "question")
        # an offer of a next step after finished work isn't one
        self.assertEqual(self.kind("The overhaul is done and live.\n\nNothing is committed yet; want me to commit it?", self.EDIT), "done")
        self.assertEqual(self.kind("Here's how it works.\n\nIf you'd like, I can look it up.", self.LOOK), "found")
        self.assertNotEqual(self.kind("It expands to `x < 0 ? -x : x`, a ternary.", self.LOOK), "question")

    def test_outcomes(self):
        self.assertEqual(self.kind("Tiling is back on now. The toggle was broken by a bug.", self.EDIT), "fixed")
        self.assertEqual(self.kind("Your own widget was the cause: its bob kept the GPU busy.", self.EDIT), "fixed")
        self.assertEqual(self.kind("I couldn't get the build to work: the linker fails.", self.RUN), "stuck")
        self.assertEqual(self.kind("Nothing is broken; the shell crashed once and restarted itself.", self.RUN), "found")
        self.assertEqual(self.kind("The islands now have a glass look on all three bars.", self.RUN), "done")
        self.assertEqual(self.kind("The cause is a stale cache in the launcher, and here is why. " * 20, self.LOOK), "found")
        self.assertEqual(self.kind("Pick 2."), "chat")


if __name__ == "__main__":
    unittest.main()
