// A line of text to type in (height 42, like the chips). The lens rests on it as on any control: Enter, A or a click
// starts typing; Enter, Esc, Tab, up and down end it (Esc puts back what was there), and so does anything else that
// takes the keyboard. `edited` comes once, at the end.
import QtQuick
import AtomSkin 1.0

Item {
    id: field

    required property var nav
    property string fkey: ""
    property string tip: ""
    property string help: ""
    property string value: ""
    property string placeholder: ""
    property int limit: 200
    property bool retries: false        // Enter on the same text tries it again (an address nobody answered at)
    property bool kept: false
    property Item sectionItem: null
    readonly property bool typing: input.activeFocus

    signal edited(string text)

    implicitWidth: 300
    implicitHeight: 42

    function start() {
        nav.typingField = field
        input.forceActiveFocus(Qt.MouseFocusReason)
        input.selectAll()
    }
    function finish(keep) {
        kept = keep
        if (!keep) input.text = value
        nav.endTyping()
    }
    function release() { input.focus = false }      // (the window's, to take the keyboard back: endTyping)

    onValueChanged: if (!typing) input.text = value
    Component.onCompleted: input.text = value

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: field.typing || fm.hovered ? (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12)) : (Skin.glass ?? Qt.rgba(1, 1, 1, 0.07))
        border.width: field.typing ? 1.5 : 1
        border.color: field.typing ? (Skin.primary ?? "#7aa2f7") : (Skin.rim ?? Qt.rgba(1, 1, 1, 0.11))

        Behavior on color { ColorAnimation { duration: 140 } }
    }

    TextInput {
        id: input
        Accessible.name: field.tip || field.placeholder
        anchors { fill: parent; leftMargin: 18; rightMargin: 18 }
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        color: Skin.ink ?? "#e6e8f0"
        selectionColor: Skin.primary ?? "#7aa2f7"
        selectedTextColor: Skin.surfaceLowest ?? "#12131a"
        font.family: Skin.uiFont || "Inter"
        font.pixelSize: 15
        font.weight: Font.Medium
        maximumLength: field.limit
        selectByMouse: true

        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Tab: case Qt.Key_Backtab: case Qt.Key_Up: case Qt.Key_Down:
                event.accepted = true
                field.finish(true)
                break
            case Qt.Key_Escape:
                event.accepted = true
                field.finish(false)
                break
            }
        }
        onActiveFocusChanged: {
            if (activeFocus) return
            deselect()
            if (field.nav && field.nav.typingField === field) field.nav.typingField = null
            text = text.trim()
            const again = field.retries && field.kept && text.length > 0
            field.kept = false
            if (text === field.value && !again) return
            field.edited(text)
            text = field.value          // (what became of it: "bavaria" is "Germany, Bavaria" now)
        }
    }

    Text {
        visible: input.text.length === 0 && field.placeholder.length > 0
        anchors { left: parent.left; right: parent.right; leftMargin: 18; rightMargin: 18; verticalCenter: parent.verticalCenter }
        text: field.placeholder
        color: Skin.ink2 ?? "#a9b1d6"
        font.family: Skin.uiFont || "Inter"
        font.pixelSize: 15
        elide: Text.ElideRight
    }

    FocusMark {
        id: fm
        anchors.fill: parent
        nav: field.nav
        fkey: field.fkey
        actionKind: "field"
        tip: field.tip
        help: field.help
        lensRadius: field.height / 2
        sectionItem: field.sectionItem
        interactiveMouse: !field.typing         // (while typing, the pointer is the text's)
        onActivated: field.start()
    }
}
