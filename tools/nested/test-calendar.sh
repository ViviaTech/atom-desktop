#!/bin/bash
# The clock island and its calendar panel (nested Plasma): it opens from the clock, shows the month and
# the day's agenda (a stand-in agenda of two calendars, events today and tomorrow), the arrows move the day, Page Down the
# month with the day (there is never one from another month beside it), and back in this month it's today again. Esc closes
# it and the keyboard goes back. With no calendar connected an empty day has the way to one; a calendar that can't be read says so.
# Exit 0 = all good.
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
export ATOM_NESTED_LOCK=1 ATOM_NESTED_ID="${ATOM_NESTED_ID:-calendar}"     # (what it writes stays inside)
cat > "$t/agenda.py" <<'PY'
import datetime as dt, json, pathlib, sys, time
now = dt.datetime.now().astimezone()
def at(days, h, m):
    return (now + dt.timedelta(days=days)).replace(hour=h, minute=m, second=0, microsecond=0).isoformat(timespec="minutes")
soon = (now + dt.timedelta(minutes=20)).replace(second=0, microsecond=0)
events = [
    {"title": "Standup with the ViVia team", "start": soon.isoformat(timespec="minutes"),
     "end": (soon + dt.timedelta(minutes=30)).isoformat(timespec="minutes"), "allDay": False, "location": "Discord", "calendar": "Work"},
    {"title": "42 study group", "start": at(0, 18, 0), "end": at(0, 20, 0), "allDay": False, "location": "42 Lisboa", "calendar": "Personal"},
    {"title": "Gym", "start": at(1, 9, 30), "end": at(1, 11, 0), "allDay": False, "location": "", "calendar": "Personal"},
    {"title": "ViVia offsite", "start": (now + dt.timedelta(days=3)).date().isoformat(), "end": (now + dt.timedelta(days=4)).date().isoformat(), "allDay": True, "location": "", "calendar": "Work"},
]
events.sort(key=lambda e: e["start"])
hol = {"2026-12-01": "Restoration of Independence", "2026-12-08": "Immaculate Conception", "2026-12-25": "Christmas Day", "2026-11-01": "All Saints' Day"}
feeds = [{"id": n, "name": n, "ok": True, "error": "", "events": 2} for n in ("Work", "Personal")]
if sys.argv[1] == "none":
    events, feeds = [], []
elif sys.argv[1] == "off":
    events, feeds = [], [{**feeds[0], "ok": False, "error": "It can't be reached."}]
out = pathlib.Path.home() / ".cache/rice/calendar.json"
new = out.with_name("calendar.new")
new.write_text(json.dumps({"updated": int(time.time()), "holidays": hol, "events": events, "feeds": feeds}))
new.replace(out)
PY
cat > "$t/appletsrc" <<'A'
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=org.kde.panel
wallpaperplugin=org.kde.image

[Containments][1][Applets][2]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][Applets][3]
immutability=1
plugin=org.kde.plasma.panelspacer

[Containments][1][Applets][4]
immutability=1
plugin=com.viviatech.clock

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.shell

[Containments][1][General]
AppletOrder=2;3;4;5
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
python3 "$T/agenda.py" two
start_plasma 7
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
for i in $(seq 30); do grep -q "island a at" "$L" && break; sleep 0.3; done
C=$(grep -o 'ATOM island calendar at [0-9]* [0-9]*' "$L" | tail -1 | awk '{print $5, $6}')
[ -n "$C" ] || C="1540 877"
step() { mark "$1"; echo "## $1" >> "$N/out/app.log"; }
for i in $(seq 30); do grep -q "app active true" "$N/out/app.log" && break; sleep 0.2; done      # (its window is up)
step "focus app";      $F move 800 450 click wait 700 type "a" wait 300
step "open calendar";  $F move $C click wait 150; shot c-grow; $F wait 900; shot c-open
step "next day";       $F key 106 wait 500; shot c-tomorrow
step "next month";     $F key 105 wait 300 key 109 wait 700; shot c-month
step "and back";       $F key 104 wait 700
step "the 31st";       $F key 109 wait 500 key 109 wait 500 key 104 wait 500 key 104 wait 500
step "esc";            $F key 1 wait 700
step "type b";         $F type "b" wait 300
python3 "$T/agenda.py" none
step "none";           $F move $C click wait 1200; shot c-none; $F key 28 wait 900
step "type c";         $F type "c" wait 300
python3 "$T/agenda.py" off
step "off";            $F move $C click wait 1200; shot c-off; $F key 1 wait 700
step end
kill $app; stop_plasma
I
chmod +x "$t/inner.sh"
export T="$t"
N=$("$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 90 | tail -1)
L="$N/out/plasmashell.log"
fail=0
check() { if grep -q -- "$2" "$3"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
check "the clock opened the calendar"      'shell kind "calendar"' "$L"
check "keyboard back to the app after Esc" 'app typed "ab"' "$N/out/app.log"
shows() { sed -n "/ATOM ## $1/,/ATOM ## $2/p" "$L" | grep -o "ATOM calendar shows .*" | awk '{print $4, $6}'; }
today=$(date +%F)
check_is() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: $2, not $3"; fail=1; fi; }
next=$(python3 -c '
import calendar, datetime as dt
d = dt.date.today()
y, m = divmod(d.year * 12 + d.month, 12)
print(dt.date(y, m + 1, min(d.day, calendar.monthrange(y, m + 1)[1])))')
check_is "the day goes along with the month" "$(shows 'next month' 'and back' | tail -1)" "$next ${next%-*}"
check_is "back in this month it's today" "$(shows 'and back' 'the 31st' | tail -1)" "$today $(date +%Y-%m)"
check_is "never a day from another month" "$(shows 'next day' 'type b' | awk 'substr($1, 1, 7) != $2' | wc -l)" 0
check "an empty day with no calendar leads to Settings" 'ATOM calendar run settings' "$L"
check "and the keyboard is back" 'app typed "abc"' "$N/out/app.log"
errs=$(grep -E "Calendar|clock|Atom" "$L" | grep -E "Error|TypeError|ReferenceError|Cannot|Unable|not a type|is not defined|Could not set|Binding loop|Invalid property|no panel for" | sort -u | head)
[ -n "$errs" ] && { echo "$errs"; fail=1; }
echo "logs: $N/out"
exit $fail
