#!/bin/bash
# The look deck (qml/Atom/look/) in a nested Plasma with two screens, walked with the keys, a controller and the pointer. Two
# sessions side by side:
#   dry   under Shell.debug: no command runs, the deck logs its state ("ATOM look {...}"). Every tab, what comes up behind it, that
#         what's lit is worn before its command, this screen and every one, each way of input, and leaving.
#   real  in a throwaway home: what's chosen is saved, for the screens it says; a row walked is one step, Undo takes it back whole,
#         and leaving keeps the rest.
#   tools/nested/test-look.sh [OUT_DIR]        (ATOM_NESTED_RUNS="dry": only that one)
set -u
here=$(cd "$(dirname "$0")" && pwd)
copy_to=${1:-}
export ATOM_NESTED_LOCK=1 ATOM_NESTED_OUTPUTS=2        # (nothing real is written, and no system bus)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
python3 - "$t" <<'PY'
import json, sys
from pathlib import Path
from PIL import Image
t = Path(sys.argv[1])
(t / "walls").mkdir()
for n, (a, b) in {"dusk": ((24, 20, 60), (240, 90, 120)), "sea": ((8, 30, 60), (80, 200, 240))}.items():
    im = Image.new("RGB", (16, 9))
    im.putdata([tuple(round(a[c] + (b[c] - a[c]) * (x / 16 * 0.4 + y / 9 * 0.6)) for c in range(3)) for y in range(9) for x in range(16)])
    im.resize((1600, 900), Image.BICUBIC).save(t / f"walls/{n}.png")
for part in ("dry", "real"):
    out = []
    for c, screen in ((1, 0), (21, 1)):
        ws = ["com.viviatech.launcher", "com.viviatech.status", "com.viviatech.clock"] + (["com.atom.test.probe"] if part == "dry" and not screen else [])
        zone = lambda i, n, **p: {"id": i, "items": n, "props": p}
        layout = {"version": 1, "zones": {"start": [zone("go", [c + 1], role="jewel")], "center": [zone("probe", [c + 4])] if len(ws) > 3 else [],
                                          "end": [zone("status", [c + 2]), zone("time", [c + 3])]}, "stash": []}
        out.append(f"[Containments][{c}]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen={screen}\nlocation=4\nplugin=com.viviatech.bar\nwallpaperplugin=org.kde.image\n")
        out += [f"[Containments][{c}][Applets][{c + 1 + i}]\nimmutability=1\nplugin={w}\n" for i, w in enumerate(ws)]
        out.append(f"[Containments][{c}][General]\nAppletOrder={';'.join(str(c + 1 + i) for i in range(len(ws)))}\nLayout={json.dumps(layout, separators=(',', ':'))}\nStyle=islands\n")
        out.append(f"[Containments][{90 + screen}]\nactivityId=\nformfactor=0\nimmutability=1\nlastScreen={screen}\nlocation=0\nplugin=org.kde.plasma.folder\nwallpaperplugin=org.kde.image\n")
    (t / part).write_text("\n".join(out))
PY
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
source "$REPO/tools/nested/deck.sh"
deck_home
start_plasma 9
R "$HOME/Pictures/Wallpapers/dusk.png" --screen all
settled 1.5
# (the Linux key codes: Tab 15, E 18, Enter 28, Ctrl 29, Z 44, Esc 1, Up 103, Down 108, Left 105, Right 106)
K() { local k; for k; do $F key "$k" wait 260; done; }
undo() { $F keydown 29 wait 40 key 44 wait 40 keyup 29 wait 300; }
exec 3> >(python3 "$REPO/tools/nested/pad.py" - > /dev/null)         # (one controller, plugged in all along)
pad() { echo "gap:300 $*" >&3; sleep "$(python3 -c "print(0.5 + 0.4 * $#)")"; }
# a click on one of the deck's parts, by the draft's own measures (LookDeck.qml): question N | answer N, LIT lit | done | every
# (the real session logs no state: the deck is where it was, with the top strip's three answers)
at() {
    python3 - "$L" "$@" <<'PY'
import json, re, sys
log, what, n = open(sys.argv[1], errors="replace").read(), sys.argv[2], [int(x) for x in sys.argv[3:]]
s = json.loads((re.findall(r"ATOM look (\{.*\})", log) or ['{"deck": [208, 547, 1184, 291], "answers": [1, 2, 3]}'])[-1])
x, y, w, h = s["deck"]
k = h / 388
many = 0.86 if len(s["answers"]) <= 5 else 0.76
px, py = {"question": lambda: (115, 120 + 44 * n[0]),
          "answer": lambda: (235 + n[0] * (190 * many + 16) + 95 * many + (190 * (1 - many) if n[1] < n[0] else 0), 175),
          "done": lambda: (w / k - 70, 51), "every": lambda: (w / k - 185, 51)}[what]()
print(round(x + px * k), round(y + py * k))
PY
}
click() { local p; p=$(at "$@"); $F move ${p% *} $((${p#* } - 6)) wait 80 move $p wait 200 click wait 500; }
if [ "$PART" = dry ]; then
mark open; python3 "$REPO/rice.py" look edit --screen Virtual-0 >> "$N/out/rice.log" 2>&1; sleep 1.5; shot open
for tab in taskbar strip launcher panels windows keyboard whole; do mark "tab $tab"; K 15; sleep 1.2; shot "tab-$tab"; done
mark style; K 15 106; sleep 0.8; shot style
mark material; K 108 106; sleep 0.8; shot material
mark every; K 18 106; sleep 0.8
mark fine; K 108 108 108 108; sleep 0.4; shot fine
mark "undo keys"; undo; sleep 0.4
mark "own colour"; K 28 106 106 106 106 106; sleep 0.3; K 28; sleep 0.6; shot colour
mark "no colour"; K 1; sleep 0.6
mark "name a mix"; K 103 106 106 106 106; sleep 0.3; K 28; sleep 0.8; shot name
mark "no name"; K 1; sleep 0.6
mark leave; K 1; sleep 1.6; shot left
mark pad; deck taskbar; sleep 1.4; pad right; shot pad
mark "pad every"; pad north down right
mark "pad on"; pad rb lb lb
mark "pad off"; pad east; sleep 1.2
mark pointer; deck taskbar; sleep 1.4; click question 0; click answer 1 0; shot pointer
mark "pointer question"; click question 1; click answer 2 0; shot pointer-question
mark "pointer every"; click every
mark "desktop"; $F move 800 200 wait 150 click wait 500; K 106; sleep 0.4      # (a click beside it, on nothing: the keys are the deck's again)
mark "pointer done"; click done; sleep 1.2
qml6 "$REPO/tools/nested/app.qml" >> "$N/out/app.log" 2>&1 & app=$!
sleep 2.5
mark "window"; deck windows; sleep 1.6; shot window
mark "in the window"; $F move 800 420 wait 150 click wait 500; K 106; sleep 0.4
mark "back on the deck"; $F move 800 700 wait 80 move 810 705 wait 400; K 106; sleep 0.4
mark card; notify-send -a "Signal" "Over the deck" "A message while the deck is open" >/dev/null 2>&1; sleep 1.8; shot card
mark "all done"; K 1; sleep 1.2
kill $app
else
state() {
    settled 0.8
    python3 - "$1" "$REPO" >> "$N/out/states" <<'PY'
import json, sys
sys.path.insert(0, sys.argv[2])
from atom import bar, options, screens, undo, util
ss = screens.screens()
wears = lambda s: {p: options.get(p + ".material", s["id"]) for p in ("taskbar", "launcher", "panels", "windows", "keyboard")}
print(json.dumps({"name": sys.argv[1], "bars": {s["name"]: bar.looks(ss).get(s["id"], {}) for s in ss}, "materials": {s["name"]: wears(s) for s in ss},
                  "sizes": {s["name"]: s["ui"] for s in ss}, "strip": {k: options.get("strip." + k) for k in ("show", "look", "size")}, "settings": {k: v for k, v in util.load_json(util.SETTINGS, {}).items() if v != {}},
                  "steps": [s["what"] for s in undo.load()["steps"]]}))
PY
}
again() { settled 0.4; rm -f "$HOME/.local/state/rice/undo.json"; }
R look save mine
again
state start
deck taskbar; sleep 1.6
K 106 106; sleep 1.2; state style; shot style
undo; sleep 1; state style.undone
K 108 106; sleep 1; state material
K 18 106; sleep 1.2; state material.every; shot every
undo; sleep 1; undo; sleep 1; state material.undone
again
K 18 108 108 108 106; sleep 1.4; state size
pad west; sleep 1.2; state size.undone
pad rb right; sleep 1; state strip; shot strip
click answer 0 1; sleep 1; state strip.click
again
deck whole; sleep 1; K 106; sleep 1.6; state whole; shot whole
undo; sleep 1.4; state whole.undone
R bar style --bar all bubbles; sleep 0.6
K 108; sleep 0.6; state saved.lit; K 28; sleep 2.6; state saved; shot saved
K 15 106 1; sleep 1.6; state left; shot left           # (the taskbar, still on Size, where it was left)
fi
exec 3>&-
stop_plasma
I
chmod +x "$t/inner.sh"
for part in ${ATOM_NESTED_RUNS:-dry real}; do
    WALLS="$t/walls" PART=$part ATOM_NESTED_ID=look-$part "$here/run.sh" --plasma "$t/$part" "$t/inner.sh" 150 | tail -1 > "$t/$part.at" &
done
wait
rc=0
for part in ${ATOM_NESTED_RUNS:-dry real}; do
N=$(cat "$t/$part.at")
python3 - "$N" "$part" <<'PY'
import json, re, sys
from pathlib import Path
N, part = Path(sys.argv[1]), sys.argv[2]
rice = (N / "out/rice.log").read_text() if (N / "out/rice.log").exists() else ""
log = (N / "out/plasmashell.log").read_text(errors="replace")
bad = 0
def want(what, ok, seen=""):
    global bad
    bad += not ok
    print(("ok   " if ok else "FAIL ") + what + (f"\n     {str(seen)[:900]}" if not ok and seen != "" else ""))
if part == "dry":
    phases = {x.split("\n")[0].rsplit(" ", 1)[0]: x for x in re.split(r"qml: ATOM ## ", log)[1:]}
    ph = lambda n: phases.get(n, "")
    states = lambda n: [json.loads(x) for x in re.findall(r"ATOM look (\{.*\})", ph(n))]
    last = lambda n: (states(n) or [{}])[-1]
    left = lambda n: 'ATOM shell kind ""' in ph(n)
    runs = lambda n: re.findall(r"ATOM theme run \S*rice.py (.*)", ph(n))
    at = lambda s, *ks: {k: s.get(k) for k in ks}
    o = last("open")
    want("`rice.py look edit` opens the deck, on the whole look", (o.get("screen"), o.get("tab"), o.get("open")) == ("Virtual-0", "whole", True), o)
    want("with the looks that come with Atom", len(o.get("answers", [])) >= 5, o.get("answers"))
    want("for this screen", o.get("on") == "Virtual-0", o.get("on"))
    want("it stands clear of the taskbar", o.get("deck") and o["deck"][1] + o["deck"][3] < 900 - 50, o.get("deck"))
    behind = {"launcher": "launcher", "panels": "control", "keyboard": "keyboard"}
    for tab in ("taskbar", "strip", "launcher", "panels", "windows", "keyboard", "whole"):
        s = last("tab " + tab)
        want(f"Tab: {tab}" + (f", with the {behind[tab]} behind it" if tab in behind else ", nothing behind it"),
             (s.get("tab"), s.get("behind")) == (tab, behind.get(tab, "")), at(s, "tab", "behind"))
        want("     its answers are there, one of them lit", bool(s.get("answers")) and s.get("lit") in s["answers"], at(s, "answers", "lit"))
    want("no window is open: a sample shows on Windows", last("tab windows").get("sample") is True and not last("tab taskbar").get("sample"))
    want("walking the tabs runs nothing", not any(runs("tab " + x) for x in ("taskbar", "strip", "launcher", "panels", "windows", "keyboard", "whole")))
    s = ph("style")
    worn, ran = s.find('"style":"bubbles"'), s.find("bar style")
    want("Right on Style: the bar wears it, and its command comes after", 0 <= worn < ran, (worn, ran, runs("style")))
    want("     on this screen", runs("style") == ["bar style --screen Virtual-0 bubbles"], runs("style"))
    m = last("material")
    want("Down, Right: another material, worn at once", (m.get("question"), ((m.get("trying") or {}).get("set") or {}).get("taskbar.material"), m.get("input")) == ("material", "satin", "keys"), m)
    want("     its command", runs("material") == ["material --id --screen Virtual-0 --part taskbar satin"], runs("material"))
    e = last("every")
    want("E: every screen", e.get("on") == "all" and runs("every") == ["material --id --screen all --part taskbar aurora"], (e.get("on"), runs("every")))
    want("Down to Fine tune", last("fine").get("question") == "fine" and bool(last("fine").get("stop")), at(last("fine"), "question", "stop"))
    c = last("own colour")
    want("Colour, walked to its end: Enter opens a colour of your own", c.get("card") == ["colour"] and any("tint tertiary" in r for r in runs("own colour")), (c.get("card"), runs("own colour")))
    want("     Esc only closes that", last("no colour").get("card") == [] and last("no colour").get("open") is True and not left("no colour"), at(last("no colour"), "card", "open"))
    c, box = last("name a mix"), last("name a mix").get("deck") or [0, 0, 0, 0]
    want("Keep as a mix: its name asked for at its button", (c.get("stop"), (c.get("card") or [""])[0]) == ("mix", "name") and c["card"][1] > box[0] + box[2] / 3 and c["card"][2] > box[1] / 3, at(c, "stop", "card", "deck"))
    want("     Esc only closes that", last("no name").get("card") == [] and not left("no name") and not runs("no name"), (last("no name").get("card"), runs("no name")))
    v = ph("leave")
    want("Esc leaves, and nothing tried on stays behind", left("leave") and re.findall(r'ATOM bar 1 .*?"style":"(\w+)"', log.split("ATOM ## pad ")[0])[-1:] == ["islands"]
         and not runs("leave"), (re.findall(r'"style":"(\w+)"', v), runs("leave")))
    p = last("pad")
    want("a controller: right, with its own hints", (p.get("input"), p.get("lit")) == ("pad", "bubbles"), at(p, "input", "lit"))
    p = last("pad every")
    want("Y: every screen; down, right: a material", (p.get("on"), p.get("question")) == ("all", "material") and "material --id --screen all --part taskbar satin" in runs("pad every"),
         (at(p, "on", "question", "lit"), runs("pad every")))
    want("RB, LB, LB: the surfaces", [k for i, k in enumerate(x["tab"] for x in states("pad on")) if not i or k != states("pad on")[i - 1]["tab"]] == ["strip", "taskbar", "whole"],
         [x["tab"] for x in states("pad on")])
    want("B leaves", left("pad off"), ph("pad off")[:300])
    p = last("pointer")
    want("the pointer: a click on an answer wears it", (p.get("input"), p.get("lit")) == ("pointer", "bubbles") and runs("pointer") == ["bar style --screen Virtual-0 bubbles"],
         (at(p, "input", "lit", "deck"), runs("pointer")))
    p = last("pointer question")
    want("a click on a question, then on an answer", (p.get("question"), p.get("lit")) == ("material", "aurora"), at(p, "question", "lit"))
    want("a click on Every screen", last("pointer every").get("on") == "all", last("pointer every").get("on"))
    want("a click on the bare desktop: the arrows still walk the deck", last("desktop").get("lit") == "matte", last("desktop").get("lit"))
    want("a click on Done leaves", left("pointer done"), last("pointer done"))
    w, i, b = last("window"), last("in the window") or last("window"), last("back on the deck")
    want("a window is open: it's the sample", w.get("tab") == "windows" and w.get("sample") is False, at(w, "tab", "sample"))
    want("clicked, it has the keys", i.get("lit") == w.get("lit"), (w.get("lit"), i.get("lit")))
    c, top = re.findall(r"ATOM card at card Over the deck (\d+) (\d+)", ph("card")), (b.get("deck") or [0, 0])[1]
    want("a message that comes meanwhile stands above the deck", bool(c) and int(c[-1][0]) < 1600 and top - 160 < int(c[-1][1]) < top - 30, (c, b.get("deck")))
    want("the pointer on the deck: it has them again", b.get("lit") not in (None, i.get("lit")), (i.get("lit"), b.get("lit")))
else:
    S = {}
    for line in (N / "out/states").read_text().splitlines():
        d = json.loads(line)
        S[d.pop("name")] = d
    differ = lambda a, b: {k: (S[a][k], S[b][k]) for k in S[a] if k != "steps" and S[a][k] != S[b][k]} if a in S and b in S else {"missing": (a, b)}
    same = lambda what, a, b: want(what, differ(a, b) == {}, json.dumps(differ(a, b)))
    A, B = "Virtual-0", "Virtual-1"
    get = lambda n, k: S.get(n, {}).get(k, {})
    want("two steps along the styles: this screen's bar wears the second", (get("style", "bars").get(A, {}).get("style"), get("style", "bars").get(B, {}).get("style")) == ("full", "islands"),
         get("style", "bars"))
    want("     and it's one step back", get("style", "steps") == ["the taskbar's new style"], get("style", "steps"))
    same("Ctrl+Z: as before the walk", "start", "style.undone")
    m = get("material", "materials")
    want("a material: this screen's taskbar, nothing else", m.get(A, {}).get("taskbar") == "satin" and
         {s: {k: v for k, v in w.items() if (s, k) != (A, "taskbar")} for s, w in m.items()} ==
         {s: {k: v for k, v in w.items() if (s, k) != (A, "taskbar")} for s, w in get("start", "materials").items()}, (get("start", "materials"), m))
    m = get("material.every", "materials")
    want("E, the next one: every screen's taskbar", [m.get(s, {}).get("taskbar") for s in (A, B)] == ["aurora", "aurora"], m)
    same("undone, both", "start", "material.undone")
    z, z0 = get("size", "sizes"), get("start", "sizes")
    want("Size: this screen's bar grows, the other's doesn't", bool(z) and z[A] > z0[A] and z[B] == z0[B], (z0, z))
    same("a controller's X: back", "start", "size.undone")
    want("RB, right: the top strip is a line", get("strip", "strip").get("look") == "line", get("strip", "strip"))
    want("a click on Pills: pills again", get("strip.click", "strip").get("look") == "pills", get("strip.click", "strip"))
    w = S.get("whole", {})
    want("a whole look, on every screen it says: style and materials in one step", w.get("steps") == ["“Clear water”"] and
         w["bars"][A]["style"] == "bubbles" and w["materials"][A]["taskbar"] == "liquid" == w["materials"][A]["launcher"], (w.get("steps"), w.get("bars"), w.get("materials")))
    same("Ctrl+Z: all of it back", "strip.click", "whole.undone")
    want("a saved look waits for Enter", get("saved.lit", "bars").get(A, {}).get("style") == "bubbles", get("saved.lit", "bars"))
    want("Enter: it's worn", get("saved", "bars").get(A, {}).get("style") == "islands" == get("saved", "bars").get(B, {}).get("style"), get("saved", "bars"))
    z, z0 = get("left", "sizes"), get("saved", "sizes")
    want("lit, then Esc at once: what was tried on is kept", bool(z) and z[A] > z0[A] and z[B] == z0[B], (z0, z))
failed = [l for l in rice.splitlines() if l.startswith("exit ") and not l.startswith("exit 0")]
want("every command worked", not failed, "\n     ".join(failed[:6]))
errs = sorted({l for l in log.splitlines() if ("Error" in l or "is not defined" in l or "not a type" in l or "inding loop" in l) and "LogoutPrompt" not in l
               and ("launcher" in l or "/Rice/" in l or "/Atom/" in l or "/AtomBar/" in l)})
want("no QML errors, opening or closing", not errs, "\n     ".join(errs[:6]))
print(f"logs: {N}/out")
sys.exit(1 if bad else 0)
PY
[ $? = 0 ] || rc=1
[ -n "$copy_to" ] && { mkdir -p "$copy_to/$part"; cp -r "$N/out/." "$copy_to/$part/"; }
rm -rf "$N/home"
done
exit $rc
