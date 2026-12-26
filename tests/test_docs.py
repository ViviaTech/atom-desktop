"""The docs match the code: the repo paths, the modules and the C++ standards README.md, AGENTS.md,
docs/ARCHITECTURE.md, CONTRIBUTING.md and modules/README.md name are the ones there are. Only what's in backticks (and
links) is read, never prose: a path that isn't in the repo yet, or not any more, is written without them."""
import re
import subprocess
import unittest
from pathlib import Path

from atom import modules

ROOT = Path(__file__).resolve().parent.parent
DOCS = ("README.md", "AGENTS.md", "docs/ARCHITECTURE.md", "CONTRIBUTING.md", "modules/README.md")
TIERS = ("README.md", "AGENTS.md", "docs/ARCHITECTURE.md", "modules/README.md")      # (they list every module)
CODE = r"\.(py|qml|js|sh|cpp|h|frag|json|toml|md|yml|service|timer|path)"
# files a doc names that are made on the machine or belong to somebody else's folder, not the repo's
ELSEWHERE = {"settings.json", "settings.last-good.json", "window-materials.json"}


def text(doc):
    return (ROOT / doc).read_text()


def ticked(doc):
    """What a doc has in backticks, code blocks included (word by word)."""
    t = text(doc)
    blocks = re.findall(r"^```[^\n]*\n(.*?)^```", t, re.S | re.M)
    spans = re.findall(r"`([^`\n]+)`", re.sub(r"^```.*?^```", "", t, flags=re.S | re.M))
    return [w for s in spans + blocks for w in s.split()]


def tracked():
    out = subprocess.run(["git", "-C", str(ROOT), "ls-files", "-co", "--exclude-standard"], capture_output=True, text=True,
                         check=True).stdout.splitlines()
    return {f for f in out if (ROOT / f).exists()}


def spelled_out(path):
    """`a/{b,c}/<id>.qml` as the patterns it stands for: a/b/*.qml, a/c/*.qml."""
    m = re.search(r"\{([^{}]*)\}", path)
    if m:
        return [p for x in m[1].split(",") for p in spelled_out(path[:m.start()] + x + path[m.end():])]
    return [re.sub(r"<[^<>]*>", "*", path)]


class Docs(unittest.TestCase):
    def test_links_lead_somewhere(self):
        """To a file that's there, and a heading it has (docs/ADDONS.md and the pages beside the code, too)."""
        pages = [ROOT / d for d in (*DOCS, "docs/ADDONS.md")] + [ROOT / d / "README.md" for d in ("qml/AtomBar/styles", "qml/AtomLock", "qml/Rice/selectors", "qml/Atom/materials")]
        anchor = lambda h: re.sub(r"[^\w -]", "", re.sub(r"\[([^]]*)\]\([^)]*\)", r"\1", h).lower()).strip().replace(" ", "-")
        lost = []
        for page in pages:
            for to in re.findall(r"\]\(([^)\s]+)\)", re.sub(r"```.*?```", "", page.read_text(), flags=re.S)):
                if re.match(r"https?:|mailto:", to):
                    continue
                path, _, head = to.partition("#")
                at = (page.parent / path).resolve() if path else page
                if not at.exists() or head and at.suffix == ".md" and head not in {anchor(h) for h in re.findall(r"^#+ (.+)$", at.read_text(), re.M)}:
                    lost.append(f"{page.relative_to(ROOT)}: {to}")
        self.assertEqual(lost, [])

    def test_the_paths_are_there(self):
        files = tracked()
        top = {f.split("/")[0] for f in files}
        names = {Path(f).name for f in files}
        gone = []
        for doc in DOCS:
            for word in ticked(doc):
                word = word.strip("()[]\"',;:").removeprefix("./")
                for p in spelled_out(word):
                    if p.split("/")[0] in top and "/" in p:
                        ok = any(ROOT.glob(p.rstrip("/")))
                    elif re.fullmatch(r"\w[\w.-]*" + CODE, p):
                        ok = p in names or p in ELSEWHERE
                    else:
                        continue
                    if not ok:
                        gone.append(f"{doc}: {word}")
            for link in re.findall(r"\]\((?!https?:|#|mailto:)([^)\s#]+)", text(doc)):
                if not ((ROOT / doc).parent / link).exists():
                    gone.append(f"{doc}: the link to {link}")
        self.assertEqual(gone, [], "named in the docs, not in the repo")

    def test_every_module_is_listed(self):
        ids = {a.id for a in modules.discover(("native", "optional"))}
        folders = {a.folder.name: a.id for a in modules.discover(("optional",))}
        for doc in TIERS:
            said = {folders.get(w.strip("/"), w) for w in ticked(doc)}
            self.assertEqual(sorted(ids - said), [], f"{doc} doesn't name these modules")

    def test_the_readme_table_is_the_registry(self):
        section = text("README.md").split("## Native Modules", 1)[1].split("\n## ", 1)[0]
        rows = re.findall(r"^\| `(\w+)` \|", section, re.M)
        self.assertEqual(sorted(rows), sorted(a.id for a in modules.discover(("native",))))

    def test_the_cpp_standards(self):
        std = {f.parent.name: m[1] for f in (ROOT / "pkg").glob("*/CMakeLists.txt")
               if (m := re.search(r"CMAKE_CXX_STANDARD\s+(\d+)", f.read_text()))}
        self.assertGreaterEqual(set(std), {"atom-native", "atom-glass", "atom-settings"})
        for doc in DOCS:
            self.assertLessEqual(set(re.findall(r"C\+\+(\d\d)", text(doc))), set(std.values()), f"{doc}: a standard nothing is built with")
            for pkg, said in re.findall(r"`(?:pkg/)?(atom-[\w-]+)/?`[^`\n]{0,60}?C\+\+(\d\d)", text(doc)):
                self.assertEqual(said, std.get(pkg), f"{doc}: pkg/{pkg} is C++{std.get(pkg)}")


if __name__ == "__main__":
    unittest.main()
