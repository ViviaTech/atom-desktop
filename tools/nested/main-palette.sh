#!/bin/bash
# Prints the path of the main (primary) screen's palette, the look the nested tests copy for their virtual screens.
# Connectors move (the 1440p was HDMI-A-1, then DP-2): never name one. Exit 2 when there's none.
#   pal=$(tools/nested/main-palette.sh) || exit 2
repo=$(cd "$(dirname "$0")/../.." && pwd)
state="$HOME/.local/state/rice"
main=$("$repo/rice.py" displays --json 2>/dev/null | python3 -c "import json, sys; print(next((d['connector'] for d in json.load(sys.stdin)['displays'] if d.get('primary')), ''))")
[ -n "$main" ] && [ -e "$state/palette-$main.json" ] || { echo "no palette for the primary screen (${main:-none})" >&2; exit 2; }
echo "$state/palette-$main.json"
