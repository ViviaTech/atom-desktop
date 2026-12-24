#!/bin/bash
# Typing on the bare desktop opens the search with the whole word in it, first letter too (Plasma's desktop hands its
# keys to KRunner's place, which Atom holds), slowly and fast, in both launcher styles, side by side. Exit 0 = all good.
#   tools/nested/test-typing.sh [OUT_DIR]      (copies the logs and shots there too)
set -u
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
out=${1:-$t/out}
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
plugin=com.viviatech.launcher

[Containments][1][Applets][3]
immutability=1
plugin=com.viviatech.shell

[Containments][1][Applets][4]
immutability=1
plugin=com.atom.test.islanda

[Containments][1][General]
AppletOrder=2;3;4

[Containments][20]
activityId=
formfactor=0
immutability=1
lastScreen=0
location=0
plugin=org.kde.plasma.folder
wallpaperplugin=org.kde.image
A
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
echo "$T_STYLE" > "$N/config/atom-test-style"
start_plasma 8
type() { mark "$1"; $F move 800 400 click wait 400; "${@:2}"; sleep 1.2; shot "$1"; $F key 1 wait 300 key 1 wait 700; }
slow() { local a=(); for c in k o n s o l e; do a+=(type $c wait 180); done; $F "${a[@]}"; }
type slow slow
type fast $F type "konsole"
type again $F type "dol"
mark end
stop_plasma
I
chmod +x "$t/inner.sh"
run() {
    local n
    n=$(T_STYLE=$1 ATOM_NESTED_ID=$1 "$here/run.sh" --plasma "$t/appletsrc" "$t/inner.sh" 90 | tail -1)
    mkdir -p "$out/$1" && cp "$n"/out/* "$out/$1/"
}
run atom & sleep 1; run simplified & wait
python3 - "$out" <<'PY'
import re, sys
fail = 0
for style in ("atom", "simplified"):
    log = open(f"{sys.argv[1]}/{style}/plasmashell.log", errors="replace").read()
    for step, want in (("slow", "konsole"), ("fast", "konsole"), ("again", "dol")):
        part = next((x for x in re.split(r"qml: ATOM ## ", log) if x.startswith(step + " ")), "")
        said = re.findall(r'ATOM search asks "([^"]*)"', part)
        ok = bool(said) and max(said, key=len) == want
        print(("ok   " if ok else "FAIL ") + f"{style}: {want}, typed {step}" + ("" if ok else f"   {said}"))
        fail |= not ok
sys.exit(fail)
PY
rc=$?
echo "logs and shots: $out"
exit $rc
