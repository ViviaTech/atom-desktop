"""`rice.py release VERSION [--critical SUMMARY] [--summary TEXT]`: cut a release (maintainers).

Checks the version is a real one and newer than this build, the tree is clean and the changelog has an
"## Unreleased" section; then sets atom/__init__.py's __version__, dates the changelog section, commits
"Release VERSION" and makes the signed tag vVERSION whose message the updater reads:

    Atom Desktop 1.2.0
    Critical: yes             (only with --critical: everyone below it is asked to update now)
    Summary: one line for the notification

The tag is signed with Atom's release key (~/.ssh/atom-release-signing, or $ATOM_SIGNING_KEY), and the key has to be
one the copies out there trust: one in the last release's atom/data/allowed_signers (it says how to change keys).
Only channels in atom/version.py OPEN take releases (alpha only, for now).
Pushing is yours: git push origin main vVERSION (the updater only sees pushed tags)."""
import os
import re
import sys
import tempfile
from datetime import date
from pathlib import Path

from . import updater, util
from .util import HOME, ROOT
from .version import OPEN, Version


def git(*a):
    return util.run("git", "-C", str(ROOT), *a, quiet=True)


def signing_key():
    return Path(os.environ.get("ATOM_SIGNING_KEY") or HOME / ".ssh/atom-release-signing").expanduser()


def trusted_keys(cur):
    """The allowed_signers the copies out there check with: the last release's (this build's, for a first one)."""
    r = git("show", f"refs/tags/{cur.tag}:atom/data/allowed_signers") if cur else None
    return r.stdout if r and r.returncode == 0 else updater.SIGNERS.read_text()


def main(args):
    if not args or args[0].startswith("-"):
        sys.exit(__doc__)
    v = Version.parse(args[0])
    if not v:
        sys.exit(f"{args[0]}: not a version (1.2.0, 1.3.0-beta.1, 1.3.0-alpha.4)")
    if v.channel not in OPEN:
        sys.exit(f"{v}: the {v.channel} channel is closed (atom/version.py OPEN: {', '.join(OPEN)}); "
                 f"release an alpha like {v.major}.{v.minor}.{v.patch}-alpha.1")
    opt = lambda k: args[args.index(k) + 1] if k in args and args.index(k) + 1 < len(args) else ""
    critical, summary = opt("--critical"), opt("--summary") or opt("--critical")
    init = ROOT / "atom/__init__.py"
    cur = Version.parse(re.search(r'__version__\s*=\s*"([^"]+)"', init.read_text())[1])
    if cur and not v > cur:
        sys.exit(f"{v} isn't newer than this build ({cur})")
    if git("status", "--porcelain", "--untracked-files=no").stdout.strip():
        sys.exit("commit or stash your changes first")
    if git("rev-parse", "--verify", "--quiet", v.tag).returncode == 0:
        sys.exit(f"{v.tag} exists already")
    key, keys = signing_key(), trusted_keys(cur)
    pub = Path(f"{key}.pub")
    if not key.is_file() or not pub.is_file():
        sys.exit(f"releases are signed, and the release key isn't here: {key} and {pub.name} beside it "
                 "($ATOM_SIGNING_KEY if it's kept elsewhere)")
    if " ".join(pub.read_text().split()[:2]) not in keys:
        sys.exit(f"{key} isn't a key the last release trusts: nobody could update to this release "
                 "(atom/data/allowed_signers says how to change keys)")
    log = ROOT / "CHANGELOG.md"
    text = log.read_text()
    if "## Unreleased" not in text:
        sys.exit("CHANGELOG.md has no '## Unreleased' section to release")
    log.write_text(text.replace("## Unreleased", f"## Unreleased\n\n## {v} ({date.today().isoformat()})", 1))
    init.write_text(re.sub(r'__version__\s*=\s*"[^"]+"', f'__version__ = "{v}"', init.read_text()))
    r = git("commit", "-q", "-m", f"Release {v}", "--", "atom/__init__.py", "CHANGELOG.md")
    if r.returncode:
        sys.exit("commit failed: " + (r.stderr or r.stdout).strip())
    msg = f"Atom Desktop {v}\n\n" + ("Critical: yes\n" if critical else "") + (f"Summary: {summary}\n" if summary else "")
    undo = f"The commit 'Release {v}' is made: undo it (git reset --hard HEAD~1) before trying again."
    r = git("-c", "gpg.format=ssh", "-c", "gpg.ssh.program=ssh-keygen", "-c", f"user.signingKey={key}", "tag", "-s", v.tag, "-m", msg)
    if r.returncode:
        sys.exit(f"tag failed: {(r.stderr or r.stdout).strip()}\n{undo}")
    with tempfile.NamedTemporaryFile("w", suffix=".signers") as f:
        f.write(keys)
        f.flush()
        try:
            updater.release(v.tag, signers=f.name)
        except updater.UpdateError as e:
            git("tag", "-d", v.tag)
            sys.exit(f"{v.tag} was dropped, copies would refuse it: {e}\n{undo}")
    print(f"Released {v} ({v.channel}{', critical' if critical else ''}). Publish it: git push origin HEAD {v.tag}")
