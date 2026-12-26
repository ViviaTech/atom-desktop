"""Wallpapers that move. A video in the wallpapers' folder has a still of its own, a picture taken from it (ffmpeg), and that's the
wallpaper for everything that works on one: the screen's in KDE, the colours, saved looks, the lock screen, the launcher's glass. Only the
desktop itself knows that it moves: moves(still) is the video, which qml/Atom/desk/Moving.qml plays over the still.

The stills are pictures like any other, in ~/.local/share/wallpapers, so what's on the screen stays there without Atom."""
import hashlib
import os
import shutil
from pathlib import Path

from . import util

EXTS = {".mp4", ".webm", ".mkv", ".mov"}
FROM = "video"          # beside a still: a link to what it was taken from


def folder():
    return util.HOME / ".local/share/wallpapers/atom-stills"


def is_video(f):
    return Path(f).suffix.lower() in EXTS


def can():
    """Can a still be taken here?"""
    return shutil.which("ffmpeg") is not None


def moves(img):
    """The video that `img` is the still of, or None (it isn't one, or its video is gone)."""
    at = Path(img).parent / FROM if img else None
    if at is None or at.parent.parent != folder():
        return None
    try:
        return at.resolve(strict=True)
    except OSError:
        return None


def still(video):
    """The still of `video`, taken now if there's none as new as it; None where it can't be (once tried, not again until the file changes)."""
    video = Path(video).absolute()
    d = folder() / hashlib.sha1(str(video).encode()).hexdigest()[:10]
    out, bad = d / (video.name + ".jpg"), d / "unreadable"
    try:
        at = video.stat().st_mtime
    except OSError:
        return None
    if _since(out, at):
        return out
    if _since(bad, at) or not can():
        return None
    d.mkdir(parents=True, exist_ok=True)
    # (a second in: many begin in black; a shorter one from its start. In a JPEG's own colour matrix: a film's is another)
    for start in ("1", "0"):
        if util.make(out, "ffmpeg", "-v", "error", "-y", "-ss", start, "-i", str(video), "-an", "-frames:v", "1", "-vf", "scale=out_color_matrix=bt601:out_range=full", "-q:v", "2", "-f", "image2", timeout=30):
            bad.unlink(missing_ok=True)
            link = d / FROM
            tmp = d / f".{os.getpid()}-{FROM}"
            tmp.symlink_to(video)
            tmp.replace(link)
            return out
    bad.touch()
    return None


def _since(f, at):
    try:
        return f.stat().st_mtime >= at
    except OSError:
        return False
