import QtQuick
import Rice

// A switch of the Control Center: the root of the file a `switch` names (docs/ADDONS.md, "Switches"). It draws nothing itself: it says
// what it is and how it is now, the Control Center draws it (a circle with its name; Atom's own Wi-Fi and Bluetooth are wide) and
// calls press(). One with a `page` has more to show: its rows (PanelRow, PanelLevel ...), opened in place.
//
//   import Atom
//   ControlSwitch {                             // the desk lamp in the corner
//       id: lamp
//       icon: on ? "lightbulb" : "light_off"
//       on: state.value === "on"
//       function press() { act("lamp", () => run([Qt.resolvedUrl("lamp.sh"), on ? "off" : "on"])) }
//   }
Item {
    id: self
    visible: false
    // ---- given
    property RicePalette pal: null              // the screen's colours, and how large things are there: what a page is drawn with
    property real ui: 1
    property string screenName: ""
    property var thing: ({})                    // what its addon.json says of it (Rice Things)
    property var options: ({})                  // its own options as they're set, by their ids
    property bool live: true                    // its add-on is on (false only for one of Atom's own: `must`)
    property bool paged: false                  // its page is what's open
    // ---- what it says
    property string icon: thing.icon || ""
    property string label: thing.name || ""     // under its circle: its name, or what it's on now ("Until 18:00")
    property string sub: ""                     // a wide one's second line
    property bool on: false
    property bool busy: false                   // working on what was asked
    property bool here: true                    // there's something to switch now; else it isn't shown, and `why` says so where they're
    property string why: ""                     // arranged ("shows on battery")
    property bool must: false                   // it shows whatever was chosen: the way back out of something that's on
    property Component page: null               // its rows, for one that has more to show than on and off
    property string title: thing.name || ""     // over the page
    property string settings: ""                // the page of Atom Settings with the rest ("kcm_bluetooth", "atom_keys")
    // ---- what it does
    function press() {}
    function enter() {}                         // the Control Center came up: time to look again at what doesn't say so by itself

    // ---- to use
    signal asked(bool open)
    function show() { asked(true) }             // open its page, and leave it
    function back() { asked(false) }
    // Whatever it does to this computer goes through here: a test session only writes down what it would have been
    function act(what, does, real) { Shell.act("control", what, does, real) }
    // A program and its arguments (a file of the add-on: Qt.resolvedUrl("bin/x")); then(what it wrote, how it ended)
    function run(argv, then) {
        const n = sh.exec("switch-" + String(thing.key || "").replace(/\W/g, "-"), argv.map(a => String(a).replace(/^file:\/\//, "")))
        if (then) waiting[n] = then
    }
    // ... one of Atom's own commands (atom help): atom(["modules", "enable", "tiling"])
    function atom(args, then) { run([sh.home + "/.config/plasma-rice/rice.py"].concat(args), then) }

    readonly property string home: sh.home
    property var waiting: ({})
    RiceShell {
        id: sh
        onNewData: (source, data) => {
            const n = source.slice(source.lastIndexOf(" ") + 1), then = self.waiting[n]
            delete self.waiting[n]
            if (then) then(String(data["stdout"] || ""), Number(data["exit code"]) || 0)
        }
    }
}
