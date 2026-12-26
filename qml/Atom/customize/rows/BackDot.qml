import QtQuick
import Atom
import Rice
import ".."

// The dot by a setting that isn't as Atom has it: press it and it is again.
Press {
    id: dot
    required property SettingRow row
    ui: dot.row.ui
    visible: !dot.row.usual
    label: "Back to normal: " + dot.row.name
    line: "You changed it. Atom has: " + dot.row.usually + ". Press to go back to that."
    width: dot.ui.d(24); height: width
    radius: width / 2
    ringGap: 0
    onPressed: dot.row.back()
    Rectangle { anchors.centerIn: parent; width: dot.ui.d(dot.lit ? 20 : 8); height: width; radius: width / 2; color: dot.lit ? dot.ui.g3 : dot.ui.pal.primary; Behavior on width { NumberAnimation { duration: Tokens.fast } } }
    Sym { anchors.centerIn: parent; ui: dot.ui; size: 15; text: "undo"; opacity: dot.lit ? 1 : 0 }
}
