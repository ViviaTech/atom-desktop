"""The functions the tests check, by name, wherever they live: when code moves, only this file changes,
and the saved outputs in tests/golden/ must still match."""
import importlib.util
import json
import sys
import tempfile
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "bin"))      # (rgb.py, the scripts)

import rgb  # noqa: E402
from atom import (addons, apps, bar, boot, faces, kde, layout, palette, panel, presets, screens, spots, style,  # noqa: E402, F401
                  terminals, theme, tokens, undo, util, vscode, walls)   # (presets: re-exported, tests read api.presets)
from atom.options import effects  # noqa: E402
from atom.options import format as names  # noqa: E402


def _script(name, rel):
    spec = importlib.util.spec_from_file_location(name, ROOT / rel)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


update_check = _script("update_check", "modules/update-check/bin/update-check.py")
clawd_intent = _script("clawd_intent", "modules/claude/bin/clawd-intent.py")

# palette
analyse = palette.analyse
mood_of = palette.mood_of
build_v2 = palette.build_v2
MOODS = palette.MOODS
contrast = palette.contrast
# apps and terminals (the terminal look as designed, not as settings.json has it today)
ansi = terminals.ansi
vscode = vscode.vscode
btop = apps.btop
mangohud = lambda p: apps.mangohud(p, "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-SemiBold.ttf")  # noqa: E731
zen_chrome = apps.zen_chrome
zen_content = apps.zen_content
zen_userjs = apps.zen_userjs
kde_scheme = kde.kde_scheme
LOOK = lambda: terminals.look({"terminal": {"font": tokens.TOKENS["font"]["mono"]}})  # noqa: E731
konsole = lambda p: terminals.konsole(p, LOOK())  # noqa: E731
konsole_tabs = lambda p: terminals.konsole_tabs(p, LOOK())  # noqa: E731
alacritty = lambda p: terminals.alacritty(p, LOOK())  # noqa: E731
# placement and screens
rim = screens.rim
top_scale = screens.top_scale
theme_args = theme.theme_args
unusable = walls.unusable


def place(img, w, h):
    """The quiet clock's place on a wallpaper, and what lies along the screen's edges."""
    grid = spots.Grid(layout.analyse(img, w, h))
    p = faces.quiet(grid, w, h)
    return {"clock": p["box"], "barStrips": layout.bar_strips(grid.scene), "backing": layout.needs_backing(p["busy"], p["contrast"])} | {
        k: p[k] for k in ("align", "ink", "contrast", "busy", "stacked")}


# design tokens, boot, bar islands, keyboards
tokens_qml = tokens.qml
limine_conf = boot.limine_conf
floor = panel.floor
bar_colors = bar.colors
vivid = rgb.vivid
led = rgb.led
key_frame = rgb.frame
# the update check
must_check = update_check.must_check
advisories = update_check.advisories
update_prompt = update_check.build_prompt
update_report = update_check.render_report
notice_keys = update_check.notice_keys
notified = update_check.told
# what Claude's answer was about, for Clawd
answer_kind = clawd_intent.classify


def own_settings(case, cfg=None, ss=()):
    """The TestCase `case` with a settings.json (`cfg`) and a state folder of its own, on the screens `ss`: options.change()
    writes there, and what it would do to the desk isn't done. Returns the folder."""
    home = Path(case.enterContext(tempfile.TemporaryDirectory()))
    for obj, name, value in ((util, "SETTINGS", home / "settings.json"), (util, "STATE", home / "state"), (util, "_locks", {}),
                             (screens, "screens", lambda *a: [dict(s) for s in ss]), (undo, "before_change", lambda *a, **k: None),
                             (effects, "run", lambda *a, **k: [])):
        case.enterContext(mock.patch.object(obj, name, value))
    case.addCleanup(lambda: [util._locks.popitem()[1].close() for _ in list(util._locks)])
    (home / "state").mkdir()
    write_settings(cfg or {})
    return home


def write_settings(cfg):
    """`cfg` ({"desk": {...}, "screens": {...}}) is the settings.json now, as this Atom writes it."""
    util.SETTINGS.write_text(json.dumps({"version": names.VERSION} | cfg))


def render_templates(p, out_dir):
    """rice.py's templates (starship, the shell colours) for palette `p`, written into out_dir."""
    saved = dict(theme.TEMPLATES)
    try:
        for name in theme.TEMPLATES:
            theme.TEMPLATES[name] = Path(out_dir) / name
        theme.render_templates(p)
    finally:
        theme.TEMPLATES.clear()
        theme.TEMPLATES.update(saved)


def fill(text, p, extra=None):
    """The template filler ({{name}}, {{name.rgb}}; extra values win over the palette)."""
    return util.fill(text, dict(p, **(extra or {})))


def build_style(variant, out_dir):
    """The Plasma Style `variant` (dark | light), generated into out_dir/<its folder>."""
    return style.build(variant, out_dir)
