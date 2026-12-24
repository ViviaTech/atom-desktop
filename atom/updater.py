"""Atom's updater (Atom Manager's engine): releases are git tags (atom/version.py: stable, beta, alpha).

    rice.py update check [--notify] [--offline]   ask GitHub for releases on your channel; --notify: a
                                                    notification from "Atom Manager" when one waits (the timer)
    rice.py update start [--force]                update to the newest release, in the background (a systemd
                                                    unit: it restarts plasmashell at the end, which would kill it
                                                    anywhere inside the desktop); --force: over a custom build
    rice.py update apply TAG [--force]            what start runs (the steps below), in the foreground
    rice.py update channel stable|beta|alpha      which releases you get (settings updates.channel; the default
                                                    is the steadiest open one: alpha, while Atom is alpha-only)
    rice.py update fresh                          a new install (install.sh runs it once a release is checked out)
    rice.py update rollback [--background]        back to the build before the last update, with the settings and the
                                                    desktop layout of then (what changed since is kept first);
                                                    --background: in its own unit, as start (Atom Manager's "Go back")

Who it manages: a copy on its own branch `atom-release` (install.sh makes one). Any other branch is a
developer copy (yours, a contributor's): the updater reports what's out but never touches it, unless you ask
it to switch to releases (that counts as custom: it asks first, and keeps your work).

An update, step by step (~/.local/state/rice/update-progress.json, read live by Atom Manager; the log in
update.log beside it):
    check     the target's own requirements (Plasma range, Wayland, packages) against this system
    backup    your build as a branch backup/<date>-<version> (and your changes, stashed and kept as a branch); a copy
              of the settings, the saved state and Plasma's layout (snapshot())
    packages  what the target needs and you lack: the distro's through one polkit prompt, the AUR's through
              your AUR helper in a terminal you watch (Arch family only for now; elsewhere it lists them)
    code      atom-release moves to the target's tag
    build     the parts that are compiled: Atom.Native, the pad's input method (rice.py install), and the
              window corners plugin when its recipe or KWin changed (makepkg, then one polkit prompt)
    install   rice.py install with the new code (links, units, the saved data's upgrade)
    restart   plasmashell
    verify    plasmashell stays up and the shell loads; if not, everything goes back to the backup (rollback)

Whose releases: every release tag is signed with Atom's release key (rice.py release), and nothing in a tag, its
version, its notes, its package list or its code, is used before this copy has checked that signature against its
OWN atom/data/allowed_signers (release() below). So the key can change: a release signed with the old key brings
the new one, and only copies that have it take what the new key signs. A tag that isn't signed, isn't what its name
says, or changed after this copy saw it isn't offered, and apply refuses it.

Critical updates: a release's annotated tag message carries `Critical: yes` (and `Summary: ...`); everyone
below it on a channel that takes it sees the banner, and the notification stays until it's answered.
ATOM_UPDATE_DRY=1 (the tests): the git work and the saved files only; nothing installed, built, restarted or notified."""
import fnmatch
import hashlib
import importlib.util
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from datetime import datetime
from pathlib import Path

# Everything an update uses is imported here, before it starts: once the code has moved, an import would bring the new
# version's module into this process, next to the old ones it already runs.
from . import caps, changes, kwin, manager, modules, told, util
from .util import CACHE, HOME, ROOT, STATE
from .version import CHANNELS, OPEN, Version, allowed, default_channel, newest

STATE_FILE = STATE / "update.json"
PROGRESS = STATE / "update-progress.json"
BACKUP_FILE = STATE / "update-backup.json"
BUILT = STATE / "update-built.json"           # what the compiled plugins were last built from
LOG = STATE / "update.log"
STATUS = CACHE / "manager-status.json"          # the launcher's gear: a dot, the critical banner
BRANCH = "atom-release"
INSTALLING = ROOT / ".git/atom-installing"      # a first install that isn't finished (install.sh leaves it)
REQS = "atom/data/requirements.json"
SIGNERS = ROOT / "atom/data/allowed_signers"    # whose releases this copy takes (ssh-keygen's format)
UNIT = "atom-plasma-updating"
UNDO_DAYS = 30                                  # how long an update can be undone by hand
SNAPSHOTS = STATE / "update-snapshots"          # the settings, state and layout from before the last update: one copy
LAYOUT = ("plasma-org.kde.plasma.desktop-appletsrc", "plasmashellrc")          # (in ~/.config: Plasma's panels and widgets)
# What a snapshot leaves out of ~/.local/state/rice, besides its folders (caches, logs, other backups): logs, locks,
# the updater's own files and update notices, and what says how something outside is right now (TV focus, the battery
# saver, dark keyboards, the windows put away under the launcher), where an old answer would be wrong.
NOT_KEPT = ("*.log*", "*.lock", "*.tmp", "*update*", "tv-focus.json", "tv-present.json", "battery-saver.json", "rgb-dark.json",
            "cleared-windows.json", "darkly-fills.json", "glass-guard.json", "builds.json", "changes.json")
DRY = os.environ.get("ATOM_UPDATE_DRY") == "1"
STEPS = ["check", "backup", "packages", "code", "build", "install", "restart", "verify"]
UNDO_STEPS = ["keep", "restore"]


# ---------------------------------------------------------------- git
def git(*args, timeout=120, check=False):
    r = util.run("git", "--no-replace-objects", "-C", str(ROOT), *args, quiet=True, timeout=timeout)
    if check and r.returncode:
        raise UpdateError(f"git {' '.join(args[:2])}: {(r.stderr or r.stdout).strip()[-300:]}")
    return r


def out(*args, timeout=60):
    r = git(*args, timeout=timeout)
    return r.stdout.strip() if r.returncode == 0 else ""


class UpdateError(Exception):
    pass


def is_checkout():
    return (ROOT / ".git").exists()


def branch():
    return out("rev-parse", "--abbrev-ref", "HEAD")


def mode():
    """managed (atom-release, or detached at a release tag) | developer (any other branch) | none (no git)."""
    if not is_checkout():
        return "none"
    b = branch()
    if b == BRANCH:
        return "managed"
    if b == "HEAD" and Version.parse(out("describe", "--tags", "--exact-match")):
        return "managed"
    return "developer"


def remote_url():
    url = out("remote", "get-url", "origin")
    return manager.https_url(url) if url else ""


def fetch():
    """The releases (every tag) and main from the repo's home, over https (no key, never a prompt). Moves
    origin/main and adds tags only: your branch and files stay as they are, and a tag this copy has keeps what it
    was. A managed copy also drops tags the repo no longer has (withdrawn releases); a developer copy keeps its own.
    (why it didn't work or '', the releases that are something else there now; None when it couldn't ask)"""
    url = remote_url()
    if not url:
        return "no remote to ask", None
    src = url + ".git" if url.startswith("https://") else out("remote", "get-url", "origin")     # (a local path: as is)
    r = git("-c", "credential.helper=", "fetch", "--porcelain", "--prune" if mode() == "managed" else "--no-prune", src,
            "refs/tags/*:refs/tags/*", "+refs/heads/main:refs/remotes/origin/main", timeout=60)
    # (--porcelain: "<flag> <old id> <new id> <ref>" per ref; "!" = left alone, a tag because it's there and differs)
    left = [line[2:].split(" ", 2) for line in r.stdout.splitlines() if line.startswith("! ")]
    moved = [ref.removeprefix("refs/tags/") for old, _, ref in left if old.strip("0")]
    if r.returncode == 0 or (left and len(moved) == len(left)):
        return "", [t for t in moved if Version.parse(t)]
    msg = (r.stderr or r.stdout).strip().splitlines()
    return msg[-1] if msg else "couldn't reach it", None


# A release tag as git stores it: what it names, its message, then the signature and nothing after it (git and
# ssh-keygen both accept text after a signature, which the signature doesn't cover).
_TAG = re.compile(r"object ([0-9a-f]{40,64})\ntype commit\ntag ([^\n]+)\ntagger [^\n]*\n\n(.*)"
                  r"-----BEGIN SSH SIGNATURE-----\n[A-Za-z0-9+/=\n]+-----END SSH SIGNATURE-----\n", re.S)
NO_KEYGEN = "releases can't be checked without ssh-keygen: install openssh"
UNSIGNED = "it isn't signed with Atom's release key"
MOVED = "it changed on the server after it came out"


def signed(oid, signers=SIGNERS):
    """Is this tag object signed by a key in `signers`? Only SSH signatures count, and everything git would take
    from the user's own configuration (another program, another list of keys, a laxer trust) is set here."""
    if not shutil.which("ssh-keygen"):
        raise UpdateError(NO_KEYGEN)
    conf = {"gpg.format": "ssh", "gpg.ssh.program": "ssh-keygen", "gpg.ssh.allowedSignersFile": signers,
            "gpg.ssh.revocationFile": "", "gpg.minTrustLevel": "fully",
            "gpg.program": "false", "gpg.openpgp.program": "false", "gpg.x509.program": "false"}
    return git(*(a for k, v in conf.items() for a in ("-c", f"{k}={v}")), "verify-tag", oid).returncode == 0


def release(tag, signers=SIGNERS):
    """{version, tag, commit, critical, summary, notes} of a release, once its tag has proved to be Atom's; an
    UpdateError with the reason when it hasn't. `commit` is what the signature covers: use it, not the name."""
    v = Version.parse(tag)
    oid = out("rev-parse", "--verify", "--quiet", f"refs/tags/{tag}")
    if not v or tag != v.tag or not oid:
        raise UpdateError("there's no such release here (check again)")
    if not signed(oid, signers):
        raise UpdateError(UNSIGNED)
    raw = util.run_bytes(["git", "--no-replace-objects", "-C", str(ROOT), "cat-file", "tag", oid], b"")
    m = _TAG.fullmatch(raw.decode("utf-8", "replace"))
    if not m or m[2] != tag:
        raise UpdateError("its tag isn't a release of that name")
    fields = {k.lower(): val.strip() for k, val in re.findall(r"^([A-Za-z-]+):\s*(.+)$", m[3], re.M)}
    return {"version": v, "tag": tag, "commit": m[1], "critical": fields.get("critical", "").lower() in ("yes", "true", "1"),
            "summary": fields.get("summary", ""), "notes": m[3].strip()}


def releases(moved=()):
    """(the releases that are Atom's, oldest first; {version: why not} for the tags that only look like one)."""
    good, refused = [], {}
    for tag in out("for-each-ref", "refs/tags", "--format=%(refname:lstrip=2)").splitlines():
        v = Version.parse(tag)
        if not v or tag != v.tag:
            continue
        try:
            if tag in moved:
                raise UpdateError(MOVED)
            good.append(release(tag))
        except UpdateError as e:
            refused[v] = str(e)
    good.sort(key=lambda r: r["version"])
    return good, refused


def current():
    """This build's version (atom/__init__.py, read fresh: the code on disk may be newer than this process)."""
    m = re.search(r'__version__\s*=\s*"([^"]+)"', (ROOT / "atom/__init__.py").read_text())
    return Version.parse(m[1]) if m else None


def channel(cfg=None):
    cfg = util.settings() if cfg is None else cfg
    c = str((cfg.get("updates") or {}).get("channel", "") or default_channel()).lower()
    return c if c in CHANNELS else default_channel()


def set_channel(c):
    if c not in CHANNELS:
        raise SystemExit(f"channel: one of {', '.join(CHANNELS)}")
    with util.edit_settings() as cfg:
        cfg.setdefault("updates", {})["channel"] = c


def in_the_way(target):
    """Your own files, unknown to git here (ignored ones too), that the checkout of `target` would replace."""
    added = out("diff", "--name-only", "--no-renames", "--diff-filter=A", "-z", "HEAD", target).split("\0")
    at = {p for f in added if f for p in (Path(f), *Path(f).parents[:-1])}
    taken = [str(p) for p in at if os.path.lexists(ROOT / p) and (str(p) in added or not (ROOT / p).is_dir())]
    return sorted(f for f in out("--literal-pathspecs", "ls-files", "--others", "-z", "--", *taken).split("\0") if f) if taken else []


def custom_reasons(target=None):
    """Why this build isn't a plain release: changed files, files of yours where `target` brings one, commits of its
    own, another branch."""
    why = []
    changed = [l for l in out("status", "--porcelain", "--untracked-files=no").splitlines() if l.strip()]
    if changed:
        why.append(f"{len(changed)} changed file{'s' if len(changed) != 1 else ''}")
    way = in_the_way(target) if target else []
    if way:
        why.append(f"{len(way)} file{'s' if len(way) != 1 else ''} of yours the update would replace")
    cur = current()
    tag_commit = out("rev-parse", "--verify", "--quiet", f"{cur.tag}^{{commit}}") if cur else ""
    if mode() == "developer":
        why.append(f"a developer copy (on {branch()})")
    elif tag_commit and tag_commit != out("rev-parse", "HEAD"):
        n = out("rev-list", "--count", f"{tag_commit}..HEAD")
        if n and n != "0":
            why.append(f"{n} commit{'s' if n != '1' else ''} of your own")
    return why


# ---------------------------------------------------------------- the system and what it needs
def _manifests(ref=None):
    """The module.json files a version ships (without a ref: this copy's), as text."""
    if not ref:
        return [f.read_text() for f in sorted((ROOT / "modules").glob("*/module.json"))]
    paths = out("ls-tree", "-r", "--name-only", ref, "modules/").splitlines()
    return [out("show", f"{ref}:{p}") for p in paths if re.fullmatch(r"modules/[^/]+/module\.json", p)]


def requirements(ref=None):
    """What a version needs: its requirements.json, with its modules' own packages (manifest `packages`) as features."""
    reqs = _requirements(ref)
    for text in _manifests(ref):
        try:
            mod = json.loads(text)
            for family, pkgs in (mod.get("packages") or {}).items():
                feats = reqs["families"][family].setdefault("features", {})
                feats[mod["id"]] = feats.get(mod["id"], []) + [p for p in pkgs if p["pkg"]]
        except (ValueError, KeyError, TypeError, AttributeError):       # (a manifest or a family it can't use)
            continue
    return reqs


def _requirements(ref=None):
    text = out("show", f"{ref}:{REQS}") if ref else ""
    if not text:
        try:
            text = (ROOT / REQS).read_text()
        except OSError:
            return {}
    try:
        return json.loads(text)
    except ValueError:
        return {}


# The families in requirements.json and what os-release calls them (ID, ID_LIKE). Any other system is "other": Atom
# doesn't know its packages' names, only which commands it needs.
FAMILIES = {"arch": {"arch", "archlinux"}, "fedora": {"fedora"}, "suse": {"suse", "opensuse"}, "debian": {"debian", "ubuntu"}}
OS_RELEASE = Path("/etc/os-release")


def distro():
    osr = {}
    try:
        for line in OS_RELEASE.read_text().splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                osr[k] = v.strip().strip('"')
    except OSError:
        pass
    ids = [osr.get("ID", ""), *osr.get("ID_LIKE", "").split()]
    family = next((f for f, names in FAMILIES.items() if names & set(ids)), "arch" if shutil.which("pacman") else "other")
    return {"name": osr.get("PRETTY_NAME", "") or osr.get("NAME", "Linux"), "family": family, "ids": ids}


def _minor(v):
    m = re.match(r"(\d+)\.(\d+)", v or "")
    return (int(m[1]), int(m[2])) if m else None


def system_check(reqs, sysinfo=None):
    """{blockers: [...], warnings: [...]} for this system against a version's requirements."""
    s = sysinfo or manager.system()
    blockers, warnings = [], []
    if not shutil.which("plasmashell"):
        blockers.append("KDE Plasma isn't installed: Atom Desktop runs on KDE Plasma")
    else:
        have, lo, hi = _minor(s.get("plasma")), _minor((reqs.get("plasma") or {}).get("min")), _minor((reqs.get("plasma") or {}).get("max"))
        if have and lo and have < lo:
            blockers.append(f"needs Plasma {reqs['plasma']['min']} or newer: this is {s['plasma']}")
        elif have and hi and have > hi:
            blockers.append(f"made for Plasma {reqs['plasma']['max']}: this is {s['plasma']} (a release for it will follow)")
    if reqs.get("session") == "wayland" and s.get("session") and s["session"].lower() != "wayland":
        blockers.append(f"runs on Plasma's Wayland session: this is {s['session']}")
    if not shutil.which("ssh-keygen"):
        blockers.append(NO_KEYGEN)
    d = distro()
    if d["family"] != "arch":
        warnings.append(f"packages aren't installed for you on {d['name']}: you get the command")
    return {"blockers": blockers, "warnings": warnings, "family": d["family"], "distro": d["name"], "ids": d["ids"]}


def wanted_packages(reqs, cfg=None, fresh=False, family="arch", ids=()):
    """[{pkg, aur}] the version needs here: required, build, the features set to on (and, fresh, recommended). By the
    name this distro (`ids`: os-release's) has for it; `none`: it has no such package."""
    cfg = util.settings() if cfg is None else cfg
    fam = (reqs.get("families") or {}).get(family) or {}
    want = list(fam.get("required", [])) + list(fam.get("build", []))
    for name, pkgs in (fam.get("features") or {}).items():
        if modules.mode(name, cfg) == "on" or (fresh and caps.feature(name, cfg)):
            want += pkgs
    if fresh:
        want += fam.get("recommended", [])
    seen, uniq = set(), []
    for p in want:
        if p["pkg"] not in seen:
            seen.add(p["pkg"])
            name = next((p[i] for i in ids if i in p), p["pkg"])
            uniq.append({"pkg": name or p["pkg"], "aur": bool(p.get("aur"))} | ({} if name else {"none": True}))
    return uniq


def _installed(pkg, family):
    """Does rpm or dpkg have it? (With rpm what provides it counts: python3-numpy is python313-numpy on openSUSE.)"""
    if family == "debian":
        return util.run("dpkg-query", "-W", "-f", "${db:Status-Status}", pkg, quiet=True, timeout=30).stdout.startswith("installed")
    return util.run("rpm", "-q", "--whatprovides", pkg, quiet=True, timeout=30).returncode == 0


def missing_packages(pkgs, family="arch"):
    """The ones that aren't installed (with pacman what provides them counts too: pacman -T)."""
    if family != "arch":
        return [p for p in pkgs if not _installed(p["pkg"], family)]
    if not pkgs or not shutil.which("pacman"):
        return list(pkgs)
    r = util.run("pacman", "-T", *[p["pkg"] for p in pkgs], quiet=True, timeout=30)
    gone = set(r.stdout.split())
    # (a group like base-devel isn't a package: pacman -T calls it missing; ask the group instead)
    for p in pkgs:
        if p["pkg"] in gone and util.run("pacman", "-Qg", p["pkg"], quiet=True).returncode == 0:
            gone.discard(p["pkg"])
    return [p for p in pkgs if p["pkg"] in gone]


def by_hand(reqs, family):
    """What the distro doesn't package and isn't here yet: [{"command", "font" or "python": its name, "run": how to get it}]."""
    fonts = {f.strip() for l in util.run("fc-list", ":", "family", quiet=True).stdout.splitlines() for f in l.split(",")}
    here = {"command": shutil.which, "font": fonts.__contains__, "python": importlib.util.find_spec}
    return [h for h in ((reqs.get("families") or {}).get(family) or {}).get("by_hand", [])
            if not all(is_here(h[kind]) for kind, is_here in here.items() if kind in h)]


def to_do_first(reqs, sysc, cfg=None):
    """On a system where Atom doesn't install packages itself: the lines that say what to do before it can go on, []
    when all it needs is there."""
    family, name = sysc["family"], sysc["distro"]
    need, hand = missing_packages(wanted_packages(reqs, cfg, family=family, ids=sysc["ids"]), family), by_hand(reqs, family)
    if none := [p["pkg"] for p in need if p.get("none")]:
        return [f"{name} has no package of {' and '.join(none)}, and Atom Desktop can't do without: it doesn't run there yet."]
    if family == "other" and hand:
        return [f"Atom Desktop doesn't know the package names of {name}. It needs these, and they aren't here yet:",
                *("  " + " ".join(f"{kind} {what}" for kind, what in h.items()) for h in hand)]
    how = [f"{reqs['families'][family]['install']} {' '.join(p['pkg'] for p in need)}"] if need else []
    how += [h["run"] for h in hand]
    return ["These come first. Paste them in a terminal:", *(f"  {x}" for x in how)] if how else []


# ---------------------------------------------------------------- check
def _status(st):
    util.save_json(STATUS, {"version": st.get("current", ""), "available": bool(st.get("available")),
                            "critical": bool(st.get("critical")), "latest": st.get("latest", ""),
                            "mode": st.get("mode", ""), "checked": st.get("checked", 0)})


def check(do_fetch=True, notify=False):
    """What's out on your channel, written to update.json (Atom Manager and the gear read it)."""
    if not is_checkout():
        st = {"checked": int(time.time()), "mode": "none", "error": "not a git copy: reinstall with install.sh"}
        util.save_json(STATE_FILE, st)
        _status(st)
        return st
    err, moved = fetch() if do_fetch else ("", None)
    old = util.load_json(STATE_FILE, {}) or {}
    if moved is None:
        moved = old.get("moved") or []
    cfg = util.settings()
    chan, cur, m = channel(cfg), current(), mode()
    rels, refused = releases(moved)
    target = newest([r["version"] for r in rels], chan)
    ahead = bool(cur and target and target > cur)
    tgt = next((r for r in rels if r["version"] == target), None) if ahead else None
    crit = [r for r in rels if cur and r["critical"] and cur < r["version"] <= (target or cur) and allowed(r["version"], chan)] if ahead else []
    reqs = requirements(tgt["commit"]) if tgt else requirements()
    sysc = system_check(reqs)
    # what this copy won't take: said about the newest one out (not about the old ones, like the alphas from before
    # releases were signed) and about any that changed
    top = newest([v for v in refused if v.tag not in moved], chan)
    said = [f"Atom Desktop {top} isn't offered: {refused[top]}"] if top and cur and top > max(cur, target or cur) else []
    said += [f"Atom Desktop {t.removeprefix('v')} isn't offered: {MOVED}" for t in moved]
    need = missing_packages(wanted_packages(reqs, cfg, family=sysc["family"], ids=sysc["ids"]), sysc["family"])
    st = {
        "checked": int(time.time()) if not err else int(old.get("checked", 0) or 0),
        "error": err,
        "mode": m,
        "branch": branch(),
        "channel": chan,
        "open": list(OPEN),                      # (channels that get releases now; the others stay empty)
        "current": str(cur) if cur else "",
        "latest": str(target) if target else "",
        "latestTag": tgt["tag"] if tgt else "",
        "latestCommit": tgt["commit"] if tgt else "",
        "available": ahead and m == "managed",
        "newer": ahead,                          # (a developer copy sees it too, it just isn't offered)
        "critical": bool(crit) and m == "managed",
        "summary": (crit[-1]["summary"] if crit else tgt["summary"] if tgt else ""),
        "notes": tgt["notes"] if tgt else "",
        "blockers": sysc["blockers"],
        "warnings": said + sysc["warnings"],
        "distro": sysc["distro"],
        "install": {"repo": [p["pkg"] for p in need if not p["aur"]], "aur": [p["pkg"] for p in need if p["aur"]]},
        "custom": custom_reasons(tgt["commit"] if tgt else None),
        "devBehind": int(out("rev-list", "--count", "HEAD..origin/main") or 0) if m == "developer" else 0,
        "notified": old.get("notified", ""),
        "moved": moved,                          # (tags that changed on the server: refused, apply reads it too)
        "releases": [{"version": str(r["version"]), "channel": r["version"].channel, "critical": r["critical"]} for r in rels[-12:]],
    }
    util.save_json(STATE_FILE, st)
    _status(st)
    if notify and st["available"] and not st["blockers"] and not DRY:
        key = st["latest"] + (":critical" if st["critical"] else "")
        if key != st["notified"] or st["critical"]:
            st["notified"] = key
            util.save_json(STATE_FILE, st)
            if offer(st) == "update":
                start(force=False)
    return st


def state():
    return util.load_json(STATE_FILE, {}) or {}


# ---------------------------------------------------------------- notifications (as "Atom Manager")
def notify(title, body, critical=False, actions=None, icon="system-software-update"):
    """A notification from Atom Manager; with actions it waits and returns the one picked ('' for none)."""
    if DRY or not shutil.which("notify-send"):
        return ""
    cmd = ["notify-send", "-a", "Atom Manager", "-i", icon, "-u", "critical" if critical else "normal"]
    for k, label in (actions or {}).items():
        cmd.append(f"--action={k}={label}")
    cmd += [title, body]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=6 * 3600 if actions else 20)
        return r.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def offer(st):
    if st["critical"]:
        return notify("Critical update for Atom Desktop", (st["summary"] or "It fixes a security problem.") + f"\nAtom Desktop {st['latest']} is ready.",
                      critical=True, actions={"update": "Update now", "later": "Later"}, icon="security-low")
    return notify(f"Atom Desktop {st['latest']} is out", st["summary"] or f"An update on the {st['channel']} channel is ready.",
                  actions={"update": "Update", "later": "Later"})


# ---------------------------------------------------------------- an update
class Progress:
    def __init__(self, target, steps=STEPS):
        self.d = {"state": "running", "target": target, "steps": list(steps), "step": "", "done": [], "message": "",
                  "started": int(time.time()), "finished": 0, "log": str(LOG)} | ({"undo": True} if steps is UNDO_STEPS else {})
        self.save()

    def save(self):
        util.save_json(PROGRESS, self.d)

    def step(self, name, message=""):
        if self.d["step"] and self.d["step"] not in self.d["done"]:
            self.d["done"].append(self.d["step"])
        self.d["step"], self.d["message"] = name, message
        log(f"-- {name}: {message}")
        self.save()
        if DRY and os.environ.get("ATOM_UPDATE_FAIL") == name:        # (the tests: a step that fails)
            raise UpdateError(f"{name} failed (test)")

    def say(self, message):
        self.d["message"] = message
        log(message)
        self.save()

    def end(self, st, message):
        if st == "done" and self.d["step"] not in self.d["done"]:
            self.d["done"].append(self.d["step"])
        self.d.update(state=st, message=message, finished=int(time.time()))
        log(f"== {st}: {message}")
        self.save()


def log(msg):
    LOG.parent.mkdir(parents=True, exist_ok=True)
    with LOG.open("a") as f:
        f.write(time.strftime("%Y-%m-%d %H:%M:%S ") + msg + "\n")


def sh(*cmd, timeout=3600, cwd=None):
    """Run a step's command, its output into the log; raise when it fails."""
    log("$ " + " ".join(map(str, cmd)))
    try:
        r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.SubprocessError) as e:
        raise UpdateError(f"{cmd[0]}: {e}")
    if r.stdout.strip():
        log(r.stdout.strip()[-4000:])
    if r.stderr.strip():
        log(r.stderr.strip()[-4000:])
    if r.returncode:
        tail = ((r.stderr.strip() or r.stdout.strip()).splitlines() or [""])[-1]
        raise UpdateError(f"{Path(str(cmd[0])).name} failed ({r.returncode}): {tail}"[:300])
    return r


def start(force=False):
    """The update, in its own transient user unit (it outlives plasmashell's restart)."""
    st = state()
    if not st.get("latestTag"):
        st = check(do_fetch=False)
    tag = st.get("latestTag")
    if not tag:
        return "nothing to update to"
    return background(["apply", tag] + (["--force"] if force else []), f"Atom Desktop update to {tag}")


def background(args, what):
    """`rice.py update ARGS` in the updater's own unit; "" or why it didn't start."""
    cmd = [sys.executable, str(ROOT / "rice.py"), "update", *args]
    if DRY:
        return " ".join(cmd)
    if util.run("systemctl", "--user", "is-active", UNIT + ".service", quiet=True).stdout.strip() in ("active", "activating"):
        return "an update is already running"
    util.run("systemctl", "--user", "reset-failed", UNIT + ".service", quiet=True)
    r = util.run("systemd-run", "--user", "--unit", UNIT, "--collect", "--quiet", "--description", what,
                 "-p", "TimeoutStopSec=30", *cmd, quiet=True)
    return "" if r.returncode == 0 else (r.stderr or r.stdout).strip()


def keep(cur, target):
    """This build as a branch backup/<date>-<version>, and what the checkout of `target` would drop of yours, taken out
    of the working tree, as <that>-changes: nothing is ever lost. Other files of yours stay where they are.
    {branch, head, was, changes, untracked, version, at}: what restore() goes back to."""
    now = datetime.now()
    name = base = f"backup/{now:%Y%m%d-%H%M}-{cur or 'unknown'}"
    n = 1
    while out("rev-parse", "--verify", "--quiet", f"refs/heads/{name}"):
        n += 1
        name = f"{base}-{n}"
    head, was = out("rev-parse", "HEAD"), branch()
    git("branch", name, head, check=True)
    changes, way = "", in_the_way(target)
    if way:
        git("--literal-pathspecs", "add", "-f", "--", *way, check=True)
    if out("status", "--porcelain", "--untracked-files=no"):
        before = out("rev-parse", "--verify", "--quiet", "stash@{0}")
        ident = ["-c", "user.name=Atom Manager", "-c", "user.email=atom-manager@localhost"]
        git(*ident, "stash", "push", "-m", f"Atom Manager {name}", check=True)
        after = out("rev-parse", "--verify", "--quiet", "stash@{0}")
        if after and after != before:
            changes = after
            git("branch", name + "-changes", changes, check=True)
            git("stash", "drop", "stash@{0}")        # (anchored on the backup branch: keep the user's stash stack clean)
    return {"branch": name, "head": head, "was": was, "changes": changes, "untracked": way,
            "version": str(cur or ""), "at": int(now.timestamp())}


def saved():
    """What a rollback puts back besides the code, as paths under the home folder: settings.json (nothing else of
    ~/.config/atom-plasma: keys and tokens live there), Plasma's layout and the saved state, with the builds
    of your materials (they go with materials.json)."""
    files = [util.SETTINGS] + [HOME / ".config" / f for f in LAYOUT]
    files += [f for f in STATE.glob("*") if (f.is_symlink() or f.is_file()) and not any(fnmatch.fnmatch(f.name, n) for n in NOT_KEPT)]
    files += [f for f in (STATE / "materials").rglob("*") if f.is_file()]
    return {f.relative_to(HOME) for f in files if f.exists() or (f.is_symlink() and f.parent == STATE)}


def _copy(src, dst):
    """A file with its mode (written whole, then renamed), or a link of the state (the wallpaper) as a link. A settings
    file you keep elsewhere and link to stays a link: what it points to is what's copied and written."""
    dst.parent.mkdir(parents=True, exist_ok=True)
    if src.is_symlink() and STATE.name == src.parent.name:
        dst.unlink(missing_ok=True)
        dst.symlink_to(src.readlink())
    else:
        dst = dst.resolve()
        tmp = dst.with_name(dst.name + ".tmp")
        shutil.copy2(src, tmp)
        tmp.replace(dst)


def snapshot():
    """Copies saved() to a new folder of SNAPSHOTS (yours alone to read) and returns its name."""
    SNAPSHOTS.mkdir(parents=True, exist_ok=True)
    d = Path(tempfile.mkdtemp(prefix=f"{datetime.now():%Y%m%d-%H%M%S}-", dir=SNAPSHOTS))
    for f in saved():
        _copy(HOME / f, d / f)
    return d.name


def only_snapshot(name):
    """Drops every snapshot but this one."""
    for d in SNAPSHOTS.glob("*"):
        if d.name != name:
            shutil.rmtree(d, ignore_errors=True)


def put_back(name):
    """The saved files as they were in a snapshot; files made since go (a layout Plasma had none of stays)."""
    d = SNAPSHOTS / name
    had = {f.relative_to(d) for f in d.rglob("*") if f.is_symlink() or f.is_file()}
    for f in saved() - had - {Path(".config") / x for x in LAYOUT}:
        (HOME / f).unlink(missing_ok=True)
    for f in had:
        _copy(d / f, HOME / f)


def backup(p, cur, to):
    """keep() this build and a snapshot() before the update to commit `to`, on record: what rollback goes back to."""
    snap = snapshot()           # (first: if there's no room for it, nothing has been touched yet)
    b = keep(cur, to) | {"to": to, "snapshot": snap}
    util.save_json(BACKUP_FILE, b)
    p.say(f"your build is kept as {b['branch']}" + (f" (your changes: {b['branch']}-changes)" if b["changes"] else ""))
    return b


def install_packages(p, need, optional=()):
    """`optional`: names Atom works without. One that can't be had is said, and the rest goes on."""
    if not need:
        p.say("nothing to install")
        return
    repo = [x["pkg"] for x in need if not x["aur"]]
    aur = [x["pkg"] for x in need if x["aur"]]
    if DRY:
        p.say(f"(dry) would install {repo} and from the AUR {aur}")
        return
    if repo:
        p.say("installing " + ", ".join(repo) + " (asks for your password)")
        sh("pkexec", "pacman", "-S", "--needed", "--noconfirm", *repo, timeout=3600)
    helper = shutil.which("paru") or shutil.which("yay")
    if aur and not helper:
        if set(aur) - set(optional):
            raise UpdateError("needs an AUR helper (paru or yay) for " + ", ".join(aur))
        p.say(f"left out: {', '.join(aur)}. They come from the AUR, which takes paru or yay; Atom works without them")
        need = [x for x in need if not x["aur"]]
    elif aur:
        p.say("building " + ", ".join(aur) + " from the AUR in a terminal")
        term = shutil.which("konsole")
        cmd = shlex.join([helper, "-S", "--needed", *aur])
        script = (f"if {cmd}; then echo; echo 'Atom Manager: done here, press Enter'; "
                  "else rc=$?; echo; echo \"Atom Manager: failed ($rc), press Enter\"; fi; read _")
        if term:
            sh(term, "--nofork", "-e", "sh", "-c", script, timeout=7200)
        else:
            sh(helper, "-S", "--needed", "--noconfirm", *aur, timeout=7200)
    left = [x["pkg"] for x in missing_packages(need)]
    changes.packages([x["pkg"] for x in need if x["pkg"] not in left])
    if must := [x for x in left if x not in optional]:
        raise UpdateError("still missing: " + ", ".join(must))
    if left:
        p.say(f"not installed: {', '.join(left)}. Atom works without them")


def plugin_stamp(plugin):
    d = ROOT / plugin["dir"]
    h = hashlib.sha1()
    for f in sorted(x for x in d.iterdir() if x.is_file() and x.suffix in ("", ".patch", ".diff") and not x.name.startswith(".")):
        h.update(f.name.encode() + f.read_bytes())
    follows = util.run("pacman", "-Q", plugin["follows"], quiet=True).stdout.strip() if plugin.get("follows") and shutil.which("pacman") else ""
    return {"recipe": h.hexdigest(), "follows": follows}


def plugins_stale(reqs):
    built = util.load_json(BUILT, {}) or {}
    stale = []
    for pl in reqs.get("plugins", []):
        if not (ROOT / pl["dir"]).is_dir():
            continue
        installed = util.run("pacman", "-Q", pl["name"], quiet=True).returncode == 0 if shutil.which("pacman") else True
        if not installed or built.get(pl["name"]) != plugin_stamp(pl):
            stale.append(pl)
    return stale


def built_packages(name, d, listed=None):
    """Pick the built package file(s) from makepkg --packagelist (handles custom PKGDEST/PKGEXT, skips -debug and .sig)."""
    if listed is None:
        listed = []
        try:
            r = subprocess.run(["makepkg", "--packagelist"], cwd=d, capture_output=True, text=True, timeout=30)
            if r.returncode == 0:
                listed = [Path(line.strip()) for line in r.stdout.splitlines() if line.strip()]
        except (OSError, subprocess.SubprocessError):
            pass
    found = [Path(p) for p in listed if Path(p).is_file() and not Path(p).name.endswith(".sig")]
    if not found:
        found = sorted((f for f in Path(d).glob(f"{name}-*.pkg.tar*") if not f.name.endswith(".sig")),
                       key=lambda f: f.stat().st_mtime)
    main = [f for f in found if not f.name.startswith(f"{name}-debug-")]
    return main or found


def build_plugins(p, reqs):
    stale = plugins_stale(reqs)
    if not stale:
        p.say("the compiled plugins are current")
        return
    built = util.load_json(BUILT, {}) or {}
    for pl in stale:
        if DRY:
            p.say(f"(dry) would build {pl['name']}")
            continue
        d = ROOT / pl["dir"]
        p.say(f"building {pl['name']}")
        sh("makepkg", "-f", "--noconfirm", "--cleanbuild", cwd=d, timeout=3600)
        pkgs = built_packages(pl["name"], d)
        if not pkgs:
            raise UpdateError(f"makepkg made no package for {pl['name']}")
        p.say(f"installing {pl['name']} (asks for your password)")
        sh("pkexec", "pacman", "-U", "--noconfirm", str(pkgs[-1]))
        changes.packages([pl["name"]])
        built[pl["name"]] = plugin_stamp(pl)
        util.save_json(BUILT, built)


def plasmashell_restarts():
    r = util.run("systemctl", "--user", "show", "-p", "NRestarts", "--value", "plasma-plasmashell.service", quiet=True)
    try:
        return int(r.stdout.strip() or 0)
    except ValueError:
        return 0


def _running_daemons():
    """Currently-active long-running Atom user services (skipping oneshots and the updater itself)."""
    cands = list((ROOT / "systemd").glob("*.service"))
    for m in modules.discover():
        cands += [Path(u) for u in m["systemd_paths"] if str(u).endswith(".service")]
    out, seen = [], set()
    for p in cands:
        if p.name in seen or p.name in (UNIT + ".service", "atom-plasma-updater.service"):
            continue
        seen.add(p.name)
        try:
            if "Type=oneshot" in p.read_text():
                continue
        except OSError:
            continue
        r = util.run("systemctl", "--user", "is-active", p.name, quiet=True)
        if r is not None and r.stdout.strip() == "active":
            out.append(p.name)
    return out


def pause():
    """Stops plasmashell and Atom's daemons: they'd write what they have in memory over files that are put back. The
    daemons it stopped, for restart_shell()."""
    if DRY:
        return []
    daemons = _running_daemons()
    for unit in (*daemons, "plasma-plasmashell.service"):
        util.run("systemctl", "--user", "stop", unit, quiet=True, timeout=60)
    return daemons


def restart_shell(paused=()):
    """plasmashell, KWin's scripts and Atom's daemons (the running ones and those pause() stopped) start over."""
    if DRY:
        return
    util.run("systemctl", "--user", "daemon-reload", quiet=True)
    util.run("systemctl", "--user", "reset-failed", "plasma-plasmashell.service", quiet=True)
    util.run("systemctl", "--user", "restart", "plasma-plasmashell.service", quiet=True, timeout=60)
    kwin.start_scripts(reload=True)
    for unit in dict.fromkeys((*paused, *_running_daemons())):
        util.run("systemctl", "--user", "restart", unit, quiet=True, timeout=30)


def verify():
    """plasmashell stays up for 25 s after its restart, and the shell's QML loads. '' or what's wrong. (restart_shell's
    reset-failed put systemd's count of its own restarts at 0, so any since then is a crash.)"""
    if DRY:
        return ""
    time.sleep(25)
    active = util.run("systemctl", "--user", "is-active", "plasma-plasmashell.service", quiet=True).stdout.strip()
    if active != "active":
        return f"plasmashell is {active or 'down'}"
    if plasmashell_restarts() > 0:
        return "plasmashell crashed after the update"
    r = util.run(sys.executable, str(ROOT / "rice.py"), "update", "selftest", quiet=True, timeout=60)
    return "" if r.returncode == 0 else "the shell doesn't load: " + (r.stdout or r.stderr).strip()[-200:]


def apply(tag, force=False):
    """The update to `tag`, step by step (module doc). Rolls back on a failure after the code moved."""
    target = Version.parse(tag)
    p = Progress(str(target) if target else tag)
    LOG.parent.mkdir(parents=True, exist_ok=True)
    log(f"==== Atom Desktop update to {tag}")
    moved = False
    b, last = None, util.load_json(BACKUP_FILE, {})
    try:
        p.step("check", "checking this system against " + tag)
        try:
            if tag in (state().get("moved") or []):
                raise UpdateError(MOVED)
            commit = release(tag)["commit"]         # (from here on this commit, whatever the tag's name does)
        except UpdateError as e:
            raise UpdateError(f"{tag} wasn't installed: {e}")
        if mode() == "developer" and not force:
            raise UpdateError("this is a developer copy: switching it to releases needs your OK")
        why = custom_reasons(commit)
        if why and not force:
            raise UpdateError("your build is custom (" + ", ".join(why) + "): it needs your OK")
        reqs = requirements(commit)
        sysc = system_check(reqs)
        if sysc["blockers"]:
            raise UpdateError("; ".join(sysc["blockers"]))
        cur = current()
        if sysc["family"] != "arch" and (first := to_do_first(reqs, sysc)):
            raise UpdateError("\n".join(first))
        need = missing_packages(wanted_packages(reqs)) if sysc["family"] == "arch" else []

        p.step("backup", "keeping your build")
        b = backup(p, cur, commit)

        p.step("packages", "what the new version needs")
        install_packages(p, need)

        p.step("code", f"moving to {tag}")
        git("checkout", "-f", "-B", BRANCH, commit, check=True)
        moved = True
        only_snapshot(b["snapshot"])

        p.step("build", "the compiled parts")
        build_plugins(p, reqs)

        p.step("install", "putting every piece in place")
        if not DRY:
            sh(sys.executable, str(ROOT / "rice.py"), "install", timeout=1800)     # (the new code: a new process)

        p.step("restart", "restarting the desktop's shell")
        restart_shell()

        p.step("verify", "making sure it came back")
        bad = verify()
        if bad:
            raise UpdateError(bad)
        p.end("done", f"Atom Desktop {target} is in place")
        notify("Atom Desktop updated", f"You're on {target}." + (f" Your old build is kept as {b['branch']}." if b and b.get("changes") else ""))
    except Exception as e:
        msg = str(e) if isinstance(e, UpdateError) else f"{type(e).__name__}: {e}"
        log(f"failed: {msg}")
        if moved and b:
            p.say(f"{msg}: going back")
            try:
                back = restore(b)
                p.end("rolledback", f"{msg}. {back}.")
                notify("Atom Desktop update undone", f"{msg}. {back}.", critical=True, icon="dialog-warning")
            except Exception as e2:
                p.end("failed", f"{msg}; going back failed too: {e2}. Your build is in {b['branch']}.")
                notify("Atom Desktop update failed", f"Your build is kept in {b['branch']}: see {LOG}", critical=True, icon="dialog-error")
        else:
            if b:           # (nothing was updated: the update before this one is still the one to undo)
                msg += restore_changes(b)
                util.save_json(BACKUP_FILE, last) if last else BACKUP_FILE.unlink(missing_ok=True)
                only_snapshot((last or {}).get("snapshot"))
            p.end("failed", msg)
            if not DRY:
                notify("Atom Desktop didn't update", msg, icon="dialog-warning")
    finally:
        try:
            check(do_fetch=False)
        except Exception as e:      # (a failed re-check must not hide the update's own result)
            log(f"re-check: {e}")
    return util.load_json(PROGRESS, {})


def restore_changes(b):
    """Put stashed changes back on top (applying the backup's own commit so an unrelated user stash is never popped).
    '' or, for the message, where they are when they don't fit."""
    if b.get("changes"):
        r = git("stash", "apply", b["changes"])
        if r.returncode:
            log(f"stash apply {b['changes']}: {(r.stderr or r.stdout).strip()[-200:]}")
            return f", but your changes couldn't be put back: they're in {b['branch']}-changes"
        if b.get("untracked"):
            git("--literal-pathspecs", "reset", "-q", "--", *b["untracked"])      # (not git's before, not git's now)
    return ""


def way_back(b):
    """The checkout that goes back to `b`, on the branch it was on. A branch of yours that has moved on since stays
    where it is: an UpdateError."""
    was = b.get("was") or BRANCH
    if was == "HEAD":
        return [b["head"]]
    tip = out("rev-parse", "--verify", "--quiet", f"refs/heads/{was}")
    if was == BRANCH or not tip:
        return ["-B", was, b["head"]]
    if tip != b["head"]:
        raise UpdateError(f"{was} has moved on since the last update")
    return [was]


def restore(b):
    """Back to the build `b` recorded: its commit (on its branch), its changes, the settings, state and layout of then,
    its install. The working tree has to be clean (keep()) or the update's own. The backup is used up, and the settings
    of until now are the snapshot that's kept. Returns what is back, as the start of a sentence."""
    git("checkout", "-f", *way_back(b), check=True)
    left = restore_changes(b)
    snap = b.get("snapshot") if (SNAPSHOTS / (b.get("snapshot") or "-")).is_dir() else ""
    now = snapshot() if snap else None
    try:
        if snap:
            put_back(snap)          # (rice.py install reads them; it can take minutes, so the desktop stays up)
        if not DRY:
            sh(sys.executable, str(ROOT / "rice.py"), "install", timeout=1800)
    finally:
        paused = pause()            # (plasmashell writes its layout on its way out: with it gone, once more)
        try:
            if snap:
                put_back(snap)
        finally:
            restart_shell(paused)   # (whatever happens, never a desktop without its shell)
    BACKUP_FILE.unlink(missing_ok=True)
    only_snapshot(now)
    return ("Your build, settings and desktop layout are back as they were" if snap
            else "Your build is back as it was, the settings stay as they are") + left


def undoable():
    """The last update's backup while it can be undone by hand, {} when there's none; an UpdateError says why it can't."""
    b = util.load_json(BACKUP_FILE, {})
    if not b:
        return {}
    kept = f"The build from before it is kept as {b['branch']}."
    days = int((time.time() - b.get("at", 0)) / 86400)
    if days > UNDO_DAYS:
        raise UpdateError(f"the last update was {days} days ago, too long to undo. {kept}")
    head, to = out("rev-parse", "HEAD"), b.get("to")        # (no `to`: a backup made by 2.0.0-alpha.2 or older)
    on_it = branch() == BRANCH and (not to or git("merge-base", "--is-ancestor", to, "HEAD").returncode == 0)
    if not on_it and head != b["head"]:         # (at b["head"]: a rollback that stopped halfway)
        raise UpdateError(f"this copy isn't on what the last update installed anymore, so there's nothing to undo. {kept}")
    try:
        way_back(b)
    except UpdateError as e:
        raise UpdateError(f"{e}, so it can't be undone. {kept}")
    return b


def undo():
    """For Atom Manager: {version, at, until} of the build "Go back" returns to, {} when it can't."""
    try:
        b = undoable()
    except UpdateError:
        return {}
    return {"version": b.get("version") or b["head"][:7], "at": b.get("at", 0), "until": b.get("at", 0) + UNDO_DAYS * 86400} if b else {}


def rollback():
    """Undo the last update by hand, while this copy is still on what it installed. What you changed or committed since
    is kept as a branch first, and the settings and layout of now as the snapshot. It shows in Atom Manager as it goes."""
    try:
        b = undoable()
    except UpdateError:
        if time.time() - util.load_json(BACKUP_FILE, {}).get("at", 0) > (UNDO_DAYS + 1) * 86400:
            BACKUP_FILE.unlink(missing_ok=True)
            only_snapshot(None)
        raise
    if not b:
        return "no update to undo"
    to = b.get("version") or b["head"][:7]
    p = Progress(to, UNDO_STEPS)
    try:
        said = _rollback(b, p)
    except BaseException as e:
        p.end("failed", str(e) if isinstance(e, UpdateError) else f"{type(e).__name__}: {e}")
        if not DRY:
            notify("Atom Desktop didn't go back", p.d["message"], icon="dialog-warning")
        raise
    p.end("done", f"You're back on Atom Desktop {to}")
    notify("Atom Desktop went back", f"You're on {to}, with the settings and the layout of then.")
    return said


def _rollback(b, p):
    p.step("keep", "keeping how it is now")
    head, to = out("rev-parse", "HEAD"), b.get("to")
    mine = keep(current(), b["head"])
    p.step("restore", "putting everything back as it was; the desktop restarts")
    try:
        back = restore(b)
    except UpdateError:
        if out("rev-parse", "HEAD") == mine["head"]:        # (it didn't get to move)
            restore_changes(mine)
        raise
    check(do_fetch=False)
    since = [mine["branch"]] if to and head not in (to, b["head"]) else []
    since += [mine["branch"] + "-changes"] if mine["changes"] else []
    return (f"{back} ({b.get('version') or b['head'][:7]})."
            + (f"\nWhat you changed in Atom since the update is kept: {' and '.join(since)}" if since else "")
            + (f"\nThe settings and layout from before this are kept too: {SNAPSHOTS}" if any(SNAPSHOTS.glob("*")) else ""))


# ---------------------------------------------------------------- a fresh install (install.sh)
def fresh():
    """The rest of a new install, from the release install.sh checked out: this system against what it needs, its
    packages, its compiled parts, rice.py install, then the running desktop (atom/first.py). Talks to a terminal. When
    it stops before the end, running install.sh again goes on from there (it leaves INSTALLING, dropped here once
    everything is in place)."""
    again = "Run the installer again to go on from here."
    if mode() != "managed":
        print("This copy isn't on a release: the installer (install.sh) checks one out first. In a developer copy, run "
              "./rice.py install instead.")
        return 1
    print("Atom Desktop: checking this system")
    reqs = requirements()
    sysc = system_check(reqs)
    for w in sysc["warnings"]:
        print("  note:", w)
    if sysc["blockers"]:
        print("Atom Desktop can't run here:")
        for x in sysc["blockers"]:
            print("  -", x)
        return 1
    env_chan = (os.environ.get("ATOM_CHANNEL") or "").strip().lower()
    if env_chan in CHANNELS:
        set_channel(env_chan)
    if sysc["family"] == "arch":
        need, must = missing_packages(wanted_packages(reqs, fresh=True)), [x["pkg"] for x in wanted_packages(reqs)]
    else:
        need, must, fam = [], [], (reqs.get("families") or {}).get(sysc["family"]) or {}
        first = to_do_first(reqs, sysc)
        if first:
            print("\n".join(first))
        more = missing_packages(wanted_packages(reqs, fresh=True, family=sysc["family"], ids=sysc["ids"]), sysc["family"])
        more = [x["pkg"] for x in more if not x.get("none") and x["pkg"] not in "\n".join(first).split()]
        if more:
            print(f"Nice to have:\n  {fam['install']} {' '.join(more)}")
        if fam.get("without"):
            print(f"Not packaged for {sysc['distro']}, so left out: {fam['without']}.")
        if first:
            print(again)
            return 1

    class Say:
        def say(self, m): print("  " + m); log(m)

    try:
        install_packages(Say(), need, [x["pkg"] for x in need if x["pkg"] not in must])
        build_plugins(Say(), reqs)
    except UpdateError as e:
        print(f"Atom Desktop isn't installed yet: {e}\n{again}")
        return 1
    if not DRY:
        print("Putting every piece in place (the first time it compiles some: a few minutes)", flush=True)
        r = subprocess.run([sys.executable, str(ROOT / "rice.py"), "install"], stdout=subprocess.PIPE, text=True)
        log(r.stdout)
        # (the whole list is in the log: here only what somebody should know)
        for line in r.stdout.splitlines():
            if line.startswith(("skipped: ", "missing: ")):
                print("  " + line)
        if r.returncode:
            print("\n".join(["Atom Desktop isn't installed yet. This didn't work:",
                             *r.stdout.partition("didn't work")[2].splitlines()[1:], f"{again} ({LOG} has the details)"]))
            return r.returncode
        print("Your desktop", flush=True)
        r = subprocess.run([sys.executable, str(ROOT / "rice.py"), "first-run"])
        if r.returncode:
            print(f"Atom Desktop isn't installed yet.\n{again}")
            return r.returncode
    INSTALLING.unlink(missing_ok=True)
    check(do_fetch=False)
    if DRY:
        print("Done.")
    return 0


def selftest():
    """The shell's QML loads (Atom, Atom.Native) the way plasmashell would: exit 0 or 1."""
    from .doctor import shell_loads
    ok = shell_loads()
    print("ok" if ok else "the shell's QML doesn't load")
    return 0 if ok else 1


# ---------------------------------------------------------------- rice.py update ...
def main(args):
    sub = args[0] if args else "check"
    force = "--force" in args
    if sub == "check":
        told.answer(check(do_fetch="--offline" not in args, notify="--notify" in args), told.update)
    elif sub == "start":
        msg = start(force=force)
        told.answer({"started": not msg, "message": msg}, told.started("Updating in the background; your desktop restarts at the end."))
    elif sub == "apply":
        if len(args) < 2:
            raise SystemExit("atom update apply TAG [--force]")
        res = apply(args[1], force=force)
        sys.exit(0 if res.get("state") == "done" else 1)
    elif sub == "channel":
        set_channel(args[1] if len(args) > 1 else "")
        told.answer(check(do_fetch=False), told.update)
    elif sub == "rollback" and "--background" in args:
        msg = background(["rollback"], "Atom Desktop going back to the version before")
        told.answer({"started": not msg, "message": msg}, told.started("Going back in the background; your desktop restarts at the end."))
    elif sub == "rollback":
        try:
            print(rollback())
        except (UpdateError, OSError) as e:
            sys.exit(str(e))
    elif sub == "fresh":
        sys.exit(fresh())
    elif sub == "selftest":
        sys.exit(selftest())
    else:
        raise SystemExit(__doc__)
