"""What keeps an add-on from taking the desktop down: plasmashell runs their QML, and one that crashes it would do so again at every
start, until systemd gives up on it. When it ends within SOON seconds of its start TWICE in a row, with one of them on that runs
code there, they're all held, the shell starts again, and a notification says which they are.

displayd (bin/displayd.py) sees the shell come and go; `atom addon off --all` does the same by hand, from a text console too."""
import subprocess
import time

from .. import util
from . import store
from .kinds import CODE, KINDS

UNIT = "plasma-plasmashell.service"
SOON, TWICE, WITHIN = 60, 2, 600        # (seconds, times, seconds from the first to the last)


class Guard:
    """What displayd knows of the shell's life. `state()`: (how often systemd started it again by itself, how it ended last)."""

    def __init__(self, state=None, now=time.monotonic):
        self.state, self.now = state or shell_state, now
        self.since, self.restarts, self.ends = None, 0, []

    def starts(self):
        self.since, self.restarts = self.now(), self.state()[0]

    def gone(self):
        """It isn't there any more: what ended() has to be told, a moment later (systemd notes how it went after that)."""
        since, self.since = self.since, None
        return None if since is None else (self.now() - since, self.restarts)

    def ended(self, life):
        """True when it's time to hold."""
        if life is None:
            return False
        (lived, before), (restarts, how) = life, self.state()
        if restarts <= before and how in ("", "success", "timeout"):       # (it was told to, and maybe took too long over it)
            return False
        t = self.now()
        self.ends = [e for e in self.ends if t - e < WITHIN] + [t] if lived <= SOON else []
        if len(self.ends) < TWICE:
            return False
        self.ends = []
        return True


def shell_state():
    r = util.run("systemctl", "--user", "show", UNIT, "-p", "NRestarts", "-p", "Result", quiet=True, timeout=10)
    said = dict(ln.partition("=")[::2] for ln in r.stdout.splitlines())
    return int(said.get("NRestarts") or 0), said.get("Result", "")


def suspects():
    """The ones that are on and have something of theirs run in the shell."""
    return [a for a in store.on() if any(KINDS[t.kind].runs == CODE and t.kind != "service" for t in a.things)]


def hold():
    """They're off, and the desktop starts without them. Their names."""
    from . import commands
    names = commands.hold([a.id for a in suspects()], "crashed")
    if names:
        util.warn("addons: held after crashes of the shell: %s", ", ".join(names))
        subprocess.run(["systemctl", "--user", "reset-failed", UNIT], capture_output=True)
        subprocess.run(["systemctl", "--user", "start", "--no-block", UNIT], capture_output=True)
        one = len(names) == 1
        util.notify(f"{_and(names)} {'is' if one else 'are'} off", "The desktop crashed twice just after it started, with " + ("it" if one else "them") + " on. It may not have been "
                    f"{'its' if one else 'their'} doing: try {'it' if one else 'one'} again with atom addon on NAME", "dialog-warning", "addons-held")
    return names


def _and(names):
    return names[0] if len(names) == 1 else ", ".join(names[:-1]) + " and " + names[-1]
