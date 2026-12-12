import QtQuick
import Atom.Native

// LiquidGlass's live mode (LiquidGlass.live, loaded by it): KWin draws the glass over what lies behind the
// window, other windows included (pkg/atom-glass). The GlassShape sends it the LiquidGlass's place and every
// input of its shader, frame by frame. Its own file, so LiquidGlass needs Atom.Native only when live.
GlassShape {}
