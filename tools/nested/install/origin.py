#!/usr/bin/env python3
"""origin.py DIR: a pretend GitHub for tools/nested/test-install.sh. DIR/src has this checkout's files (saved or not)
as two releases, v9.0.0-alpha.1 and v9.0.0-alpha.2, signed by a throwaway key; DIR/origin.git only the first one, until the
other is pushed; DIR/install.sh is the installer with that key in the place of Atom's."""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))
from tests.test_updater import Releases, git  # noqa: E402


class Two(Releases):
    pass


Two.tmp = out = Path(sys.argv[1]).resolve()
subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "key", "-f", str(out / "key")], check=True)
src = out / "src"
Two.copy_tree(src)
git(src, "init", "-q", "-b", "main")
Two.trust(src, "key")
Two.release(src, "9.0.0-alpha.1", "Summary: The first one.")
subprocess.run(["git", "clone", "-q", "--bare", str(src), str(out / "origin.git")], check=True)
(src / "docs/second.md").write_text("The second release.\n")
Two.release(src, "9.0.0-alpha.2", "Summary: The second one.")
text = (ROOT / "install.sh").read_text()
key, = [line for line in text.splitlines() if line.startswith("key=")]
(out / "install.sh").write_text(text.replace(key, f"key='{(src / 'atom/data/allowed_signers').read_text().strip()}'"))
