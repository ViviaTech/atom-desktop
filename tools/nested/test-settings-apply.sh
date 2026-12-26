#!/bin/bash
# Atom Settings' Apply (nested KWin, a throwaway home): it saves only what was changed on the page, over what another
# part of Atom saved meanwhile; a settings.json that can't be read is never written over and the page says so, its
# changes still there; leaving or closing with "Apply" waits until it's saved. An add-on's page is drawn from its
# addon.json (here one added to the throwaway home): a line typed in, a switch, a number, saved together. The weather's city is
# looked up (in a stand-in for the place search) before it's kept, and the holidays' region goes by its name. A calendar's
# address is pasted, looked at, connected with Apply and removed the same way; a page that isn't one isn't kept.
# ATOM_SETTINGS_BIN: another build than ~/.local/bin's. Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
export ATOM_SETTINGS_BIN=${ATOM_SETTINGS_BIN:-$HOME/.local/bin/atom-settings}
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
pal=$("$REPO/tools/nested/main-palette.sh" 2>/dev/null)
real=$HOME
export HOME="$N/home" ATOM_RICE_ROOT="$REPO"
C="$HOME/.config/atom-plasma/settings.json"
mkdir -p "$(dirname "$C")" "$HOME/.local/state/rice" "$HOME/.local/share"
ln -s "$real/.local/share/fonts" "$HOME/.local/share/fonts"
[ -n "$pal" ] && cp "$pal" "$HOME/.local/state/rice/palette.json" && cp "$pal" "$HOME/.local/state/rice/palette-Virtual-0.json"
echo '{"version": 4, "pad": {"speed": 1500}, "mine": 1}' > "$C"
save() { cp "$C" "$N/out/$1.json"; }
"$ATOM_SETTINGS_BIN" --width 1500 --height 860 atom_battery > "$N/out/settings.log" 2>&1 & app=$!
sleep 5
$F key 106 wait 300 key 28 wait 400                                # from the first switch to the keyboard lights'
echo '{"launcher": {"size": 1.2}}' | python3 "$REPO/rice.py" settings patch
$F keydown 29 key 31 keyup 29 wait 1500; shot applied; save applied
$F key 28 wait 300; echo '{"pad": {"speed": 15' > "$C"          # a hand edit gone wrong
$F keydown 29 key 31 keyup 29 wait 1500; shot refused; save refused
cp "$N/out/applied.json" "$C"; $F key 28 wait 700; shot back
$F move 280 312 click wait 700; shot guard                      # Features: unsaved changes first
$F key 28 wait 2500; shot features; save left
$F move 1354 502 click wait 500                                 # Battery saver: On (it has no unit to start)
$F move 1511 64 click wait 700; shot closing                    # the window's x
$F key 28 wait 2500; save closed
kill -0 $app 2>/dev/null && { echo "still running" >> "$N/out/settings.log"; kill $app; }

mkdir -p "$N/probe"                                             # one somebody added
cat > "$N/probe/addon.json" <<'J'
{"format": 1, "id": "test.probe", "name": "Probe", "line": "An add-on for a test", "version": "1", "atom": "2.0", "on": false, "options": [
  {"id": "tint", "name": "Tint", "default": true, "look": true},
  {"id": "name", "name": "Name", "type": "text", "default": "Jarvis", "group": "Who it is", "line": "What it's called."},
  {"id": "loud", "name": "Loud", "group": "Sound"},
  {"id": "level", "name": "Level", "type": "number", "default": 0.5, "min": 0, "max": 1, "step": 0.05, "group": "Sound"}],
  "brings": [{"kind": "switch"}]}
J
python3 "$REPO/rice.py" addon add "$N/probe" --yes >> "$N/out/addon.log" 2>&1
"$ATOM_SETTINGS_BIN" --width 1500 --height 860 atom_module_test.probe >> "$N/out/settings.log" 2>&1 & app=$!
sleep 5; shot module
$F key 106 wait 400 key 108 wait 400                            # into the page, down to the name
$F key 28 wait 300 key 49 key 23 key 49 key 24 wait 300; shot typing
$F key 28 wait 400 key 15 wait 700                              # nino, kept; on to the next section
$F key 28 wait 400 key 108 wait 400 key 106 wait 200 key 106 wait 400; shot staged     # Loud on, Level + 2 steps
$F keydown 29 key 31 keyup 29 wait 2500; shot saved; save module
$F key 103 wait 400 key 103 wait 400 key 28 wait 300 key 30 wait 200 key 1 wait 400     # typed over, then Esc
$F keydown 29 key 31 keyup 29 wait 1200; save module2
kill $app

mkdir -p "$N/py"
cat > "$N/py/sitecustomize.py" <<'P'
import io, json, urllib.parse, urllib.request
CAL = """BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//t//
X-WR-CALNAME:Work
BEGIN:VEVENT
UID:1@t
SUMMARY:Standup
DTSTART:%s
RRULE:FREQ=DAILY;COUNT=3
END:VEVENT
END:VCALENDAR
"""
def urlopen(url, timeout=None):
    url = getattr(url, "full_url", url)
    if url == "https://cal.test/work.ics":
        import datetime
        return io.BytesIO((CAL % f"{datetime.date.today() + datetime.timedelta(1):%Y%m%d}T090000").replace("\n", "\r\n").encode())
    if url == "https://cal.test/page":
        return io.BytesIO(b"<html>Sign in</html>")
    if "geocoding" not in str(url):
        raise OSError("no network in this test")
    name = dict(urllib.parse.parse_qsl(urllib.parse.urlsplit(url).query))["name"]
    braga = {"id": 1, "name": "Braga", "admin1": "Braga District", "country": "Portugal", "country_code": "PT",
             "feature_code": "PPLA", "population": 193324, "latitude": 41.55, "longitude": -8.42}
    return io.BytesIO(json.dumps({"results": [braga] if name == "braga" else []}).encode())
urllib.request.urlopen = urlopen
P
export PYTHONPATH="$N/py"
"$ATOM_SETTINGS_BIN" --width 1500 --height 860 atom_place >> "$N/out/settings.log" 2>&1 & app=$!
sleep 5
$F key 106 wait 400 key 28 wait 300 key 45 key 21 key 45 key 28 wait 1500; shot place-unknown      # "xyx": no such city
$F keydown 29 key 31 keyup 29 wait 1200; save place-unknown
$F key 28 wait 300 key 48 key 19 key 30 key 34 key 30 key 28 wait 1500; shot place-found           # "braga"
$F key 108 wait 300 key 108 wait 300 key 108 wait 300 key 28 wait 300 key 48 key 30 key 47 key 30 key 19 key 23 key 30 key 28 wait 500     # "bavaria"
$F keydown 29 key 31 keyup 29 wait 2500; shot place-saved; save place
$F key 103 wait 300 key 28 wait 300 keydown 29 key 31 keyup 29 wait 2500; shot place-none; save place-none
paste() { echo -n "$1" | wl-copy; $F key 28 wait 300 keydown 29 key 30 keyup 29 wait 100 keydown 29 key 47 keyup 29 wait 200 key 28 wait 1500; }
secrets() { cp "$HOME/.config/atom-plasma/secrets.json" "$N/out/$1.json" 2>/dev/null; stat -c %a "$HOME/.config/atom-plasma/secrets.json" > "$N/out/$1.mode" 2>/dev/null; cp "$HOME/.cache/rice/calendar.json" "$N/out/$1-calendar.json" 2>/dev/null; }
$F key 103 wait 300                                                  # up to the calendars' field
paste "https://cal.test/page"; shot calendar-page
$F keydown 29 key 31 keyup 29 wait 800; secrets cal-page
paste "webcal://cal.test/work.ics"; shot calendar-found
$F keydown 29 key 31 keyup 29 wait 2500; shot calendar-connected; secrets cal-on
$F key 103 wait 300 key 28 wait 400; shot calendar-gone
$F keydown 29 key 31 keyup 29 wait 2500; secrets cal-off
kill $app
I
chmod +x "$t/inner.sh"
N=$("$here/run.sh" "$t/inner.sh" 190 | tail -1)
rm -r "$t"
python3 - "$N/out" <<'P'
import json, sys
from pathlib import Path
out, bad = Path(sys.argv[1]), 0
def check(what, got, want):
    global bad
    ok = got == want
    bad += not ok
    print("ok  " if ok else "FAIL", what, "" if ok else f"{got} != {want}")
base = {"version": 4, "pad": {"speed": 1500}, "mine": 1, "launcher": {"size": 1.2}}
applied = json.loads((out / "applied.json").read_text())
check("only what changed was saved, over the other change", applied, {**base, "battery_saver": {"keyboard_lights": False}})
check("a broken settings.json stays as it was", (out / "refused.json").read_text().strip(), '{"pad": {"speed": 15')
check("leaving with Apply saved the page's change", json.loads((out / "left.json").read_text()),
      {**base, "battery_saver": {"keyboard_lights": True}})
closed = json.loads((out / "closed.json").read_text())
check("closing with Apply saved the Features page", closed.get("modules"), {"battery_saver": {"mode": "on"}})
check("and it closed", "still running" in (out / "settings.log").read_text(), False)
module = json.loads((out / "module.json").read_text())["modules"]["test"].get("probe")
check("an add-on's options are saved together, its look left alone", module, {"config": {"name": "nino", "loud": True, "level": 0.6}})
check("Esc puts back what was typed over", json.loads((out / "module2.json").read_text())["modules"]["test"].get("probe"), module)
def place(name):
    c = json.loads((out / f"{name}.json").read_text())
    return c.get("weather"), c.get("calendar")
check("a city nobody finds isn't kept", place("place-unknown"), (None, None))
check("a city and a region are, by name", place("place"), ({"city": "braga"}, {"holidays": "de-by_de"}))
check("no holidays at all", place("place-none"), ({"city": "braga"}, {"holidays": "none"}))
check("a web page isn't kept as a calendar", (out / "cal-page.json").exists(), False)
def secret(name):
    return json.loads((out / f"{name}.json").read_text())["calendar"]["feeds"]
check("a calendar is, by its name", secret("cal-on"), [{"url": "https://cal.test/work.ics", "name": "Work"}])
check("its address is for its owner only", (out / "cal-on.mode").read_text().strip(), "600")
cal = json.loads((out / "cal-on-calendar.json").read_text())
check("its events are in Atom's calendar", [e["title"] for e in cal["events"]], ["Standup"] * 3)
check("without the address", "cal.test/" in json.dumps(cal), False)
check("and it can be removed", (secret("cal-off"), json.loads((out / "cal-off-calendar.json").read_text())["events"]), ([], []))
print("shots:", out)
sys.exit(bool(bad))
P
