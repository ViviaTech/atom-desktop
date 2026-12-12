#!/bin/sh
# Meta+Esc (net.local.rice-gamemenu.desktop): Game Keeper's game menu over the game in front (bin/pad.py menu: through
# the controller daemon when it runs, else on its own; nothing but a short notice when no game has the focus).
# kglobalaccel caches this shortcut's Exec line until relogin: keep this path, change only the body.
exec python3 "$(dirname "$(readlink -f "$0")")/pad.py" menu
