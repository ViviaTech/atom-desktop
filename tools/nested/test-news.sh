#!/bin/bash
# Notifications in a nested Plasma, with a pretend app that says what reaches it (newsapp.py). Sessions side by side:
#   job     a file copy says what and where to; Pause, Go on and Stop reach the app; its card put away, it's still in the list
#   reply   an answer typed on the card: it stays through the pointer leaving, its time running out and another message;
#           Enter sends it, Esc gives up; the page behind has the keyboard back both times
#   list    a message keeps its buttons once its card has gone, opens in place, and answers; "more"; the keys; Delete
#   undo    Clear all and one app's Clear close nothing for five seconds; Undo brings back the same list, new ones still new
#   place   on an Atom bar: no hint comes up under a card; a panel opened over a card's spot sends it aside, and back
#   keys    Meta+S and Meta+N open and close their panels, Meta+C stays with what has it; a key given on KDE's page works and
#           is in the hint; the System panel's tabs and button are reached with them too
#   quiet   Do Not Disturb, yours or one an app asks for, holds the cards but not a critical one; the list has them all
#   sound   (a home of its own) what comes in is heard: one sound for a burst, its app's own where it has one, none while it's quiet;
#           a job that took a while is heard as it's done
#   tools/nested/test-news.sh [PART...]            exit 0 = all good
set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir "$t/walls" && cp "$(ls "$HOME"/Pictures/Wallpapers/*.* | head -1)" "$t/walls/" && export WALLS=$t/walls
export MAIN_PAL=$("$here/main-palette.sh") || exit 2
{
    printf '[Containments][1]\nactivityId=\nformfactor=2\nimmutability=1\nlastScreen=0\nlocation=4\nplugin=org.kde.panel\nwallpaperplugin=org.kde.image\n\n'
    n=2; ids=""
    for p in com.viviatech.shell com.atom.test.probe org.kde.plasma.panelspacer com.viviatech.status com.viviatech.clock; do
        printf '[Containments][1][Applets][%s]\nimmutability=1\nplugin=%s\n\n' $n $p
        ids="$ids${ids:+;}$n"; n=$((n + 1))
    done
    printf '[Containments][1][General]\nAppletOrder=%s\n' "$ids"
} > "$t/appletsrc"
cat > "$t/appletsrc-place" <<'A'
[Containments][1]
activityId=
formfactor=2
immutability=1
lastScreen=0
location=4
plugin=com.viviatech.bar
wallpaperplugin=org.kde.image

[Containments][1][Applets][2]
immutability=1
plugin=com.atom.test.probe

[Containments][1][Applets][4]
immutability=1
plugin=com.viviatech.status

[Containments][1][Applets][5]
immutability=1
plugin=com.viviatech.clock

[Containments][1][Applets][6]
immutability=1
plugin=com.viviatech.shell

[Containments][1][Applets][7]
immutability=1
plugin=com.viviatech.sysstats

[Containments][1][General]
AppletOrder=2;4;5;6;7
Layout={"version":1,"zones":{"start":[{"id":"a","items":[2,7],"props":{}}],"center":[],"end":[{"id":"status","items":[4],"props":{}},{"id":"clock","items":[5],"props":{}}]},"stash":[6]}
A
printf '[mine]\n_k_friendly_name=Mine\nthing=Meta+C,none,Thing\n' > "$t/shortcuts"
cat > "$t/inner.sh" <<'I'
#!/bin/bash
source "$ATOM_NESTED/env.sh"
if [ $PART = sound ]; then
    source "$REPO/tools/nested/home.sh"
    own_home
    R set sounds.notice on; R set sounds.done on
fi
source "$REPO/tools/nested/news.sh"
[[ $PART = place || $PART = keys ]] && printf '[PlasmaViews][Panel 1]\nfloating=0\n\n[PlasmaViews][Panel 1][Defaults]\nthickness=52\n' > "$N/config/plasmashellrc"
palette
kwriteconfig6 --file kdeglobals --group KDE --key AnimationDurationFactor 0
start_plasma 7
news_start
qml6 "$REPO/tools/nested/page.qml" >> "$A" 2>&1 & page=$!
$F move 500 400 wait 1500 click wait 300
step() { mark "$1"; echo "## $1" >> "$A"; }
last() { tac "$L" | awk -v m="$1 " 'index($0, m) { print $(NF-1), $NF; exit }'; }
island() { grep -o "ATOM island $1 at [0-9]* [0-9]*" "$L" | tail -1 | awk '{print $5, $6}'; }
at() { last "ATOM news at $1"; }           # in the list
card() { last "ATOM card at $1"; }         # on a card
kw() { python3 -c "import sys; sys.path.insert(0, sys.argv[2]); from atom import kwinscript; print(kwinscript.run(sys.argv[1], answer=True))" "$1" "$REPO"; }
hints() { echo "hints $(kw 'answer(workspace.stackingOrder.filter(w => w.tooltip && w.width > 1).length)')" >> "$A"; }
press() { [ -n "$1" ] && $F move $1 wait 150 click wait "${2:-600}"; }
ana='"app":"ZapZap","icon":"com.rtosta.zapzap","reply":true,"buttons":{"read":"Mark as read"}'
META=125
UP=103 DOWN=108 ENTER=28 ESC=1 DEL=111 TAB=15 MENU=127
case $PART in
job)
    app '{"job":"copy","title":"Copying","totalFiles":1,"totalBytes":4000000000,"processedBytes":1200000000,"speed":23300000,"percent":30,"descriptionValue1":"/a/Holiday video.mkv","descriptionValue2":"/run/media/user/USB stick/Holiday video.mkv","destUrl":"file:///run/media/user/USB stick"}'
    $F wait 1200; shot job
    step pause;   press "$(card Pause)"
    step goon;    press "$(card Pause)"           # (the same button)
    step hide;    C=$(card "card job"); $F move $C wait 300; X=$(( ${C% *} + 166 )); Y=$(( ${C#* } - 38 )); $F move $X $Y wait 200 click wait 900; $F move 500 400 wait 300; shot job-hidden
    step list;    press "$(island notifications)" 1500; shot job-list
    app '{"update":"copy","processedBytes":3000000000,"percent":75}'; $F wait 400
    step stop;    press "$(at Stop)" 900
    step fails;   app '{"job":"bad","title":"Copying","totalFiles":1,"totalBytes":100,"processedBytes":50,"percent":50,"descriptionValue1":"/a/b.iso","destUrl":"file:///x/Backup"}'; $F wait 800
                  app '{"end":"bad","error":112,"text":"The disk is full."}'; $F wait 1200; shot job-failed
    ;;
reply)
    app "{\"say\":\"a1\",\"title\":\"Ana\",\"text\":\"Are you coming tonight?\",$ana}"
    $F wait 1200
    step start;   press "$(card Reply)" 700
    step type;    $F type "on my" wait 300
                  app "{\"say\":\"a2\",\"title\":\"Ana\",\"text\":\"The others are here\",$ana}"
                  $F move 500 300 wait 8000 type " way" wait 300; shot reply
    step send;    $F key $ENTER wait 1000
    step after;   $F type "p" wait 400
    app "{\"say\":\"b1\",\"title\":\"Rui\",\"text\":\"And you?\",$ana}"; $F wait 1200
    step again;   press "$(card Reply)" 700; $F type "no" wait 200
    step giveup;  $F key $ESC wait 900
    step after2;  $F type "q" wait 400; shot reply-after
    ;;
list)
    for i in 1 2 3 4 5; do app "{\"say\":\"r$i\",\"title\":\"Rui\",\"text\":\"number $i\",$ana}"; done
    app '{"say":"u","app":"Updates","title":"14 updates are ready","text":"The system and 3 apps"}'
    $F wait 8500
    step open;    press "$(island notifications)" 1500; shot list
    step keys;    $F key $DOWN wait 200 key $DOWN wait 200 key $DOWN wait 200 key $ENTER wait 1200
    step answer;  $F key $ENTER wait 400 type "fine" wait 200 key $ENTER wait 900
    step more;    press "$(at "1 more")" 1100; shot list-more
    step button;  press "$(at "message 1")" 1000; press "$(at "Mark as read")" 900
    step delete;  $F key $DOWN wait 200 key $UP wait 200 key $DEL wait 700
    step menu;    $F key $MENU wait 900
    step esc;     $F key $ESC wait 700 type "z" wait 300
    ;;
undo)
    for i in 1 2 3; do app "{\"say\":\"r$i\",\"title\":\"Rui\",\"text\":\"number $i\",$ana}"; done
    app '{"say":"u","app":"Updates","title":"14 updates are ready","text":"The system and 3 apps"}'
    $F wait 400
    step open;    press "$(island notifications)" 1500
    step clear;   press "$(at "Clear all")" 1100; shot undo
    step undo;    press "$(at Undo)" 1300; shot undone
    step one;     press "$(at Clear)" 1100; shot undo-one
    step wait;    $F wait 5200; shot undo-gone
    step close;   $F key $ESC wait 500
    ;;
place)
    app '{"say":"b","app":"Battery","title":"Plug in now","text":"4 % left","critical":true}'
    $F wait 1500; I=$(island control)
    # (over the clock first: no leave reaches the bar in here, so the hover on it would never start anew)
    rest() { $F move 1560 874 wait 300 move $I wait 200 move $(( ${I% *} + 2 )) ${I#* } wait 1600; }
    step under;   rest; hints; shot under
    step aside;   $F move $I wait 200 click wait 1600; shot aside
    step back;    $F key $ESC wait 1600; shot back
    app '{"take":"b"}'; $F wait 900
    step alone;   rest; hints; shot alone
    ;;
quiet)
    own() { kwriteconfig6 --notify --file plasmanotifyrc --group DoNotDisturb --key Until "$@"; $F wait 700; }
    step own;     own "2099,1,1,0,0,0"; app "{\"say\":\"a\",\"title\":\"Held\",\"text\":\"by you\",$ana}"; $F wait 1500
    step critical; app '{"say":"c","app":"Battery","title":"Plug in now","text":"4 % left","critical":true}'; $F wait 1500; shot quiet; app '{"take":"c"}'
    step over;    own --delete ""; app "{\"say\":\"b\",\"title\":\"Shown\",\"text\":\"again\",$ana}"; $F wait 1500; app '{"take":"b"}'; $F wait 900
    step app;     app '{"hush":true}'; app "{\"say\":\"d\",\"title\":\"Held\",\"text\":\"by an app\",$ana}"; $F wait 1500
    step list;    press "$(island notifications)" 1500; shot quiet-list
    ;;
sound)
    step burst;   app '{"say":"a","app":"Mail","title":"One","text":"x"}'; app '{"say":"b","app":"Mail","title":"Two","text":"y"}'; $F wait 1800
    step own;     app '{"say":"c","app":"Chat","title":"Three","text":"z","sound":"bell"}'; $F wait 1800
    step held;    kwriteconfig6 --notify --file plasmanotifyrc --group DoNotDisturb --key Until "2099,1,1,0,0,0"; $F wait 700
                  app '{"say":"d","app":"Mail","title":"Four","text":"x"}'; $F wait 1500
                  kwriteconfig6 --notify --file plasmanotifyrc --group DoNotDisturb --key Until --delete ""; $F wait 700
    step job;     app '{"job":"copy","title":"Copying","totalBytes":100,"processedBytes":50,"percent":50}'; app '{"job":"short","title":"Copying","totalBytes":100,"processedBytes":50,"percent":50}'
                  $F wait 1500; app '{"end":"short"}'; $F wait 7500
    step done;    app '{"end":"copy"}'; $F wait 1200
    ;;
keys)
    chord() { $F keydown $META wait 60 key $1 wait 60 keyup $META wait "${2:-1300}"; }
    app '{"say":"b","app":"Battery","title":"Plug in now","text":"4 % left"}'; $F wait 8500
    step news;    chord 49; shot key-news
    step again;   chord 49 900
    step control; chord 31; shot key-control
    step other;   chord 46; $F key $ESC wait 900
    step page;    python3 - <<'P' >> "$A" 2>&1
import dbus
a = dbus.Interface(dbus.SessionBus().get_object("org.kde.kglobalaccel", "/kglobalaccel"), "org.kde.KGlobalAccel")
key = dbus.Struct((dbus.Array([0x10000000 + 0x08000000 + ord("C"), 0, 0, 0], signature="i"),), signature="ai")
a.setForeignShortcutKeys(["atom_desktop", "calendar", "", ""], dbus.Array([key], signature="(ai)"))
P
                  $F wait 400 keydown $META keydown 56 wait 60 key 46 wait 60 keyup 56 keyup $META wait 1300 key $ESC wait 900
    step hint;    $F move 700 300 wait 300 move 1560 874 wait 200 move 1562 875 wait 1500; shot key-hint
    step stats;   press "$(island stats)" 900; $F key $DOWN wait 200 key 106 wait 200 key $ENTER wait 500; shot key-stats; $F key $UP wait 300
    cp "$N/config/kglobalshortcutsrc" "$N/out/keys"
    ;;
esac
step end
kill $page $newsapp; stop_plasma
I
chmod +x "$t/inner.sh"
parts=("$@"); [ $# -gt 0 ] || parts=(job reply list undo place quiet keys sound)
for p in "${parts[@]}"; do
    rc=appletsrc keys=
    [[ $p = place || $p = keys ]] && rc=appletsrc-place
    [ $p = keys ] && keys="$t/shortcuts"
    PART=$p ATOM_NESTED_KEYS=$keys ATOM_NESTED_LOCK=1 ATOM_NESTED_ID="news-$p" "$here/run.sh" --plasma "$t/$rc" "$t/inner.sh" 75 2>&1 | tail -1 > "$t/$p" &
done
wait
fail=0
ok() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: wanted '$3', got '$2'"; fail=1; fi; }
# between NAME: the lines of FILE from step NAME to the next one
between() { awk -v m="## $1" 'index($0, m) == 1 || index($0, "ATOM " m " ") { on = 1; next } /## / { on = 0 } on' "$2"; }
has() { if between "$2" "$4" | grep -q -- "$3"; then echo "ok   $1"; else echo "FAIL $1: no '$3' in '$2'"; fail=1; fi; }
hasnt() { if between "$2" "$4" | grep -q -- "$3"; then echo "FAIL $1: '$3' in '$2'"; fail=1; else echo "ok   $1"; fi; }
for p in "${parts[@]}"; do
    N=$(cat "$t/$p"); L="$N/out/plasmashell.log"; A="$N/out/app.log"
    echo "-- $p   ($N/out)"
    case $p in
    job)
        has "Pause on the card reaches the app" pause "job pause copy" "$A"
        has "and Go on" goon "job resume copy" "$A"
        hasnt "its card put away, the copy goes on" hide "job stop" "$A"
        has "it's in the list still" list "ATOM news at Stop" "$L"
        has "Stop in the list reaches the app" stop "job stop copy" "$A"
        has "one that fails says so" fails "ATOM news at Dismiss" "$L" ;;
    reply)
        has "the answer is sent, whole" send "news reply a1 on my way" "$A"
        hasnt "its card stayed up meanwhile" type "news closed a1" "$A"
        has "the page has the keyboard back" after 'page typed "p"' "$A"
        hasnt "Esc sends nothing" giveup "news reply" "$A"
        has "and gives the keyboard back too" after2 'page typed "pq"' "$A" ;;
    list)
        has "the messages of cards that went keep their buttons" keys "ATOM news at Reply" "$L"
        has "the keys walk to a message" keys 'ATOM news focus message' "$L"
        has "answered, the focus goes to the next message" answer 'ATOM news focus message "message [0-9]"' "$L"
        has "an answer from the list is sent" answer "news reply r[0-9] fine" "$A"
        has "\"more\" shows the rest" more "ATOM news at message 1 " "$L"
        has "a button in the list reaches the app" button "news action r1 read" "$A"
        has "Delete puts one away" delete "news closed" "$A"
        has "so does the Menu key (the pad's X)" menu "news closed" "$A"
        has "Esc closes and gives the keyboard back" esc 'page typed "z"' "$A" ;;
    undo)
        has "Clear all offers a way back" clear "ATOM news at Undo" "$L"
        hasnt "and closes nothing yet" clear "news closed" "$A"
        hasnt "Undo: nothing was closed" undo "news closed" "$A"
        order() { between "$1" "$L" | grep -o "ATOM news at message [0-9]*" | awk '{print $NF}' | tail -4 | paste -sd' '; }
        ok "and the list is as it was" "$(order undo)" "$(order open)"
        has "one app's Clear leaves the other" one "ATOM news at Undo" "$L"
        has "five seconds later it's gone for good" wait "news closed r3" "$A"
        hasnt "the other app's stay" wait "news closed u" "$A" ;;
    place)
        where() { between "$1" "$L" | grep "ATOM card at card" | tail -1 | awk '{print $(NF-1), $NF}'; }
        has "no hint under a card" under "hints 0" "$A"
        has "a hint again once it's gone" alone "hints 1" "$A"
        first=$(sed '/ATOM ## aside/q' "$L" | grep "ATOM card at card" | tail -1 | awk '{print $(NF-1), $NF}'); aside=$(where aside)   # (the last: the bar was filling up)
        [ -n "$aside" ] && [ "$aside" != "$first" ]; ok "a panel sends it aside ($first to $aside)" $? 0
        ok "and it comes back" "$(where back)" "$first" ;;
    quiet)
        hasnt "Do Not Disturb holds a card" own "ATOM card at" "$L"
        has "but not a critical one" critical "ATOM card at card Plug in now" "$L"
        has "cards again once it's over" over "ATOM card at card Shown" "$L"
        hasnt "an app may ask for it too" app "ATOM card at" "$L"
        ok "the list has them" "$(between list "$L" | grep -o "ATOM news at message [0-9]*" | sort -u | wc -l)" 2
        has "their buttons too" list "ATOM news at Reply" "$L" ;;
    sound)
        heard() { between "$1" "$L" | grep -c "ATOM news run sound $2"; }
        ok "two at once make one sound" "$(heard burst notice)" 1
        ok "one with a sound of its own has that" "$(heard own "of its own") $(heard own notice)" "1 0"
        ok "nothing while it's quiet" "$(heard held "")" 0
        ok "a short job says nothing" "$(heard job "")" 0
        ok "a long one is heard as it's done" "$(heard done done)" 1 ;;
    keys)
        has "Meta+N opens the notifications" news 'shell kind "notifications"' "$L"
        has "and closes them" again 'shell kind ""' "$L"
        has "Meta+S the control center" control 'shell kind "control"' "$L"
        hasnt "Meta+C is somebody's: it stays theirs" other 'shell kind "calendar"' "$L"
        ok "and is still on it" "$(grep '^thing=' "$N/out/keys")" "thing=Meta+C,none,Thing"
        has "one given on KDE's page works" page 'shell kind "calendar"' "$L"
        has "the System panel's tabs are on the keys' way" stats 'ATOM stats focus stop "RAM"' "$L"
        has "and so is its button" stats 'ATOM stats focus stop "monitor"' "$L"
        ok "KDE's page has them as Atom Desktop's" "$(sed -n '/^\[atom_desktop\]/,/^$/p' "$N/out/keys" | grep -c 'Atom Desktop\|=Meta+[SN],Meta+[SN],\|calendar=Meta+Alt+C')" 4 ;;
    esac
    errs=$(grep -E "Toasts|Notify|News|Walker|Answer|JobLines|IconPush|status|sysstats|Hotkeys|Portal" "$L" | grep -E "Error|Cannot|Unable|not a type|is not defined|Could not set|Binding loop|Invalid property|no panel for" | sort -u | head)
    [ -n "$errs" ] && { echo "$errs"; fail=1; }
done
exit $fail
