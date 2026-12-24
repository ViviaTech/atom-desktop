"""What people read says Atom (AGENTS.md: "Atom Desktop" or "Atom"). The names Atom had before live on only in paths, ids and
the files the boot and login screens were given as root (renaming those would ask for the password again).

    python3 -m unittest tests.test_names
"""
import ast
import json
import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OLD = re.compile(r"(?<![\w./~-])rice(?![\w/.-])|atom plasma|rice\.py", re.I)
# whose texts are files' own (a generated file says who wrote it) or keep an old name to find it
NOT_SHOWN = {"atom/boot.py": "installed as root", "atom/uninstall.py": "takes the boot theme's old block out", "atom/tokens.py": "writes code", "atom/vscode.py": "a theme's own file"}
COMMENT = re.compile(r"^\s*(#|//|/\*|\*)|[Gg]enerated by|[Ww]ritten by")
COMMAND = re.compile(r"plasma-rice/|^\s*rice\.py (next|prev|random) --screen focused$|\./rice\.py install\b")
OLD_NAMES = {("atom/apps.py", 'color_theme = "rice"'), ("atom/install.py", "Atom Plasma")}      # (btop's theme id; names to find)


def tracked(*ends):
    out = subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\n")
    return [f for f in out if f.endswith(ends) and not f.startswith(("tests/", "tools/", "docs/")) and (ROOT / f).is_file() and not (ROOT / f).is_symlink()]


def python_texts(path):
    tree = ast.parse(path.read_text())
    docs = {id(n.body[0].value) for n in ast.walk(tree) if isinstance(n, (ast.Module, ast.FunctionDef, ast.ClassDef, ast.AsyncFunctionDef))
            and n.body and isinstance(n.body[0], ast.Expr) and isinstance(n.body[0].value, ast.Constant)}
    for n in ast.walk(tree):
        if isinstance(n, ast.Constant) and isinstance(n.value, str) and id(n) not in docs and " " in n.value.strip():
            yield from ((n.lineno, line) for line in n.value.splitlines())


def qml_texts(path):
    for i, line in enumerate(path.read_text().splitlines(), 1):
        for m in re.finditer(r'"((?:\\.|[^"\\])*)"|`([^`]*)`', re.sub(r"(^|\s)//.*", "", line)):
            yield i, m[1] or m[2] or ""


class Names(unittest.TestCase):
    def test_nothing_shown_says_the_old_ones(self):
        found = []
        for f in tracked(".py", ".qml"):
            if f in NOT_SHOWN:
                continue
            for line, text in (python_texts if f.endswith(".py") else qml_texts)(ROOT / f):
                if " " in text.strip() and OLD.search(text) and not COMMENT.search(text) and not COMMAND.search(text) and (f, text.strip()) not in OLD_NAMES:
                    found.append(f"{f}:{line}: {text.strip()[:120]}")
        self.assertEqual(found, [], "\n".join(found))

    def test_the_names_kde_shows_are_atom_s(self):
        """The titles and lines of the widgets, effects and scripts, as KDE lists them."""
        seen = 0
        for f in tracked("metadata.json"):
            plugin = json.loads((ROOT / f).read_text()).get("KPlugin") or {}
            for key in ("Name", "Description"):
                seen += 1
                self.assertIsNone(OLD.search(plugin.get(key, "")), f"{f}: {plugin.get(key)}")
        self.assertGreater(seen, 20)

    def test_the_control_center_has_one_name(self):
        for f in tracked(".qml"):
            for line, text in qml_texts(ROOT / f):
                self.assertNotRegex(text, r"Quick settings", f"{f}:{line}")      # (people still search for it: a search's words have it)


if __name__ == "__main__":
    unittest.main()
