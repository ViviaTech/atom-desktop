"""Atom's library. rice.py (the command line) and the programs in bin/ (apps.py, boot.py, rgb.py, ...)
are the entry points the widgets, units, shortcuts and hooks run; the work happens here.

    util       folders, settings.json, safe writes, running commands, the log, templates, fonts
    palette    wallpaper -> palette (palette v2: moods, accents, surfaces, terminal colours)
    tokens     design tokens -> qml/Rice/Tokens.qml
    walls      the wallpaper collection: picking, checking, thumbnails, palettes (cached)
    presets    themes (presets) and hand-picked colours (overrides)
    screens    outputs and desktops, per-screen palettes, glass, desk layout, bar islands and clocks
    theme      the re-theme and picks, the Customize page's data, hand-picked colour commands
    kde        KDE config files, the colour scheme, the Plasma Style variant, the lock screen
    kwin       window border colours; window chrome (once, `rice.py setup`)
    terminals  ANSI colours, Konsole, Alacritty
    vscode     VS Code's Rice theme
    apps       btop, MangoHud, Zen, fastfetch; Dolphin and Darkly setup
    icons      the icon theme (Papirus-Rice folder colours when that's the theme)
    layout     where the desk's clock and music card sit on a wallpaper
    panel      plasmashell scripting, the bars' widgets and thickness
    bar        Atom's bars (com.viviatech.bar): templates, conversion, what they can hold
    style      the Plasma Style "Rice" / "Rice-Light" generator
    boot       Limine, Plymouth and the login screen
"""

__version__ = "2.0.0-alpha.3"
