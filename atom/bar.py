"""The Atom Bar (docs/taskbar/README.md): Atom's own panel container (plasmoids/com.viviatech.bar, qml/AtomBar),
which replaces KDE's org.kde.panel container on Atom's bars. This module grows into the bar's Python side
(layouts, creating and converting bars, the `rice.py bar` commands: LEDGER.md P2); for now it gives the colours
the bar styles need that QML can't work out itself (they need OKLCh), as each screen palette's `_bar`."""
from . import palette
from .panel import mix


def deep(c, top):
    """An accent as a jewel tone: no lighter than `top`, with enough colour to glow (greys stay grey)."""
    L, C, H = palette.to_oklch(c)
    return palette.oklch(min(L, top), max(C, 0.11) if C >= 0.03 else C, H)


def colors(p):
    """A screen palette's `_bar`: the launcher jewel's gradient (primary to tertiary as jewel tones) and its edge
    (the same values atom/panel.py launcher_style gives Panel Colorizer)."""
    pri = p["primary"]
    ter = p.get("tertiary", pri)
    return {"jewelA": deep(pri, 0.56), "jewelB": deep(ter, 0.48), "jewelEdge": mix(pri, "#ffffff", 0.25)}
