#!/bin/bash
# The whole test suite in about half a minute: tests/ with CI's environment, one process per test file, eight at a time
# (`python3 -m unittest discover -s tests` runs the same tests one after the other, in about four). The two slowest files
# are split further; a class whose tests are numbered steps stays whole, as they build on each other.
#   tools/suite.sh [REPO]       exit 0 = every job ran and passed; the logs stay when one didn't
cd "${1:-$(dirname "$0")/..}" || exit 2
O=$(mktemp -d /tmp/atomsuite.XXXX); export O
mkdir "$O/home"         # (an empty home, as CI's: nothing of yours is read, or missed only there)
one() {
    local s=$EPOCHREALTIME
    env -u QML_XHR_ALLOW_FILE_READ -u QML_XHR_ALLOW_FILE_WRITE -u WAYLAND_DISPLAY HOME="$O/home" nice -n 5 sh -c 'case $1 in
        *.py) exec python3 -m unittest discover -s tests -p "$1";;
        *) cd tests && PYTHONPATH=.. exec python3 -m unittest "$1";; esac' _ "$1" > "$O/$1.log" 2>&1
    echo "$? $(awk -v a="$s" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.1f", b - a }') $1 $(grep -oE '^Ran [0-9]+' "$O/$1.log" | cut -c5-)" >> "$O/verdicts"
}
export -f one
(cd tests && PYTHONPATH=.. python3 - test_desk_clock test_updater <<'P') > "$O/split"
import sys
import unittest


def ids(suite):
    for t in suite:
        if isinstance(t, unittest.TestSuite):
            yield from ids(t)
        else:
            yield t.id()


for m in sys.argv[1:]:
    classes = {}
    for i in ids(unittest.defaultTestLoader.loadTestsFromName(m)):
        cls, name = i.rsplit(".", 1)
        classes.setdefault(cls, []).append(name)
    for cls, names in classes.items():
        steps = m == "test_updater" or any(n[5:6].isdigit() for n in names)
        print(*([cls] if steps else [f"{cls}.{n}" for n in names]), sep="\n")
P
# (the slow ones first, so none is left running alone at the end)
{ cat "$O/split"; printf '%s\n' test_rice.py test_power.py test_qmllint.py test_lock.py
  (cd tests && ls test_*.py) | grep -vxE '(test_desk_clock|test_updater)\.py'; } | awk '!seen[$0]++' > "$O/jobs"
: > "$O/verdicts"
xargs -P 8 -I{} bash -c 'one {}' < "$O/jobs"
jobs=$(wc -l < "$O/jobs"); ran=$(wc -l < "$O/verdicts"); failed=$(grep -c '^[^0]' "$O/verdicts")
echo "$ran of $jobs jobs, $(awk '{ t += $4 } END { print t }' "$O/verdicts") tests, $failed failed"
echo "slowest: $(sort -k2 -rn "$O/verdicts" | head -4 | awk '{ printf "%s %ss  ", $3, $2 }')"
if [ "$ran" = "$jobs" ] && [ "$failed" = 0 ] && [ -s "$O/split" ]; then rm -r "$O"; exit 0; fi
grep '^[^0]' "$O/verdicts" | awk '{ print "FAILED", $3 }'; grep -hE '^(FAIL|ERROR):' "$O"/*.log
echo "logs: $O"; exit 1
