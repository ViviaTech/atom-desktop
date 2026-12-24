#!/bin/bash
# Prints the path of the main (primary) screen's palette, the look the nested tests copy for their virtual screens.
# Connectors move (the 1440p was HDMI-A-1, then DP-2): never name one. Exit 2 when there's none.
#   pal=$(tools/nested/main-palette.sh) || exit 2
# ATOM_TEXT=1.5: a copy of it as with the system's text that much larger (atom/displays.py text_scale).
repo=$(cd "$(dirname "$0")/../.." && pwd)
state="$HOME/.local/state/rice"
main=$("$repo/rice.py" displays --json 2>/dev/null | python3 -c "import json, sys; print(next((d['connector'] for d in json.load(sys.stdin)['displays'] if d.get('primary')), ''))")
[ -n "$main" ] && [ -e "$state/palette-$main.json" ] || { echo "no palette for the primary screen (${main:-none})" >&2; exit 2; }
[ -n "${ATOM_TEXT:-}" ] || { echo "$state/palette-$main.json"; exit 0; }
python3 - "$state/palette-$main.json" "$ATOM_TEXT" "${TMPDIR:-/tmp}/atom-palette-text-$UID.json" <<'P'
import json, sys
p, k = json.load(open(sys.argv[1])), float(sys.argv[2])
open(sys.argv[3], "w").write(json.dumps(p | {n: round(p.get(n, 1) * k, 2) for n in ("_scale", "_standard", "_topScale")}))
print(sys.argv[3])
P
