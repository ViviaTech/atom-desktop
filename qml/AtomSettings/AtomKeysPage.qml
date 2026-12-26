// Atom › Atom's keys: the keys that work anywhere, by what they're for (atom/keys.py asks KDE for them). Pressing a row
// listens for its new keys; one somebody else has is only taken when that's agreed to. No Apply: KDE has a key at once.
import QtQuick
import QtQuick.Layouts
import AtomSkin 1.0
import AtomSettingsBackend 1.0
import "controls"

Item {
    id: keysPage

    required property var nav

    readonly property bool twoCols: width >= 940
    readonly property var groups: {
        const out = []
        for (const r of AtomKeys.rows) {
            let g = out.find(x => x.name === r.group)
            if (!g) out.push(g = { name: r.group, rows: [] })
            g.rows.push(r)
        }
        return out
    }
    readonly property bool anyChanged: AtomKeys.rows.some(r => r.changed)
    property var says: ({})             // what a row says for a moment instead of its keys: { id: words }

    function nameOf(id) { const r = AtomKeys.rows.find(x => x.id === id); return r ? r.name : "" }
    function say(id, words) {
        says = { [id]: words }
        sayTimer.restart()
    }
    function keysOf(code) { return AtomKeys.words(code).join("+") }

    implicitWidth: 1000
    implicitHeight: col.implicitHeight

    Component.onCompleted: AtomKeys.refresh()
    Component.onDestruction: AtomKeys.stop()

    Timer { id: sayTimer; interval: 4200; onTriggered: keysPage.says = ({}) }

    Connections {
        target: AtomKeys
        function onGiven(id, code) {
            keysPage.says = ({})
            keysPage.nav.showToast(code ? keysPage.nameOf(id) + ": " + keysPage.keysOf(code) : keysPage.nameOf(id) + " has no key now", code ? "check" : "backspace")
        }
        function onCatchingChanged() { if (!AtomKeys.catching) keysPage.says = ({}) }
        function onRefused(id, why) { keysPage.say(id, why) }
        function onInUse(id, code, holders) {
            const k = keysPage.keysOf(code), who = holders.join(", ")
            keysPage.nav.askOwn({ title: k + " is in use", glyph: "swap_horiz", yes: "Use it here", no: "Leave it there",
                                  body: who + (holders.length > 1 ? " have" : " has") + " it now, and would be left without it if you use it for “" + keysPage.nameOf(id) + "”." },
                                () => AtomKeys.give(id, code, true))
        }
        function onKeptBack(kept) {
            if (kept.length > 0)
                keysPage.nav.showToast(kept.map(k => k[1]).join(", ") + (kept.length > 1 ? " stay" : " stays") + " with " + kept[0][2], "info")
            else
                keysPage.nav.showToast("Back to Atom's own", "undo")
        }
    }

    component Keycaps: Row {
        id: caps
        property var words: []
        property bool lit: false
        spacing: 5
        Repeater {
            model: caps.words
            delegate: Row {
                id: one
                required property string modelData
                required property int index
                spacing: 5
                Text {
                    visible: one.index > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: "+"
                    color: Skin.ink2 ?? "#a9b1d6"
                    font.family: Skin.uiFont || "Inter"
                    font.pixelSize: 13
                }
                Rectangle {
                    width: Math.max(32, capText.implicitWidth + 18)
                    height: 30
                    radius: 8
                    color: caps.lit ? Qt.alpha(Skin.primary ?? "#7aa2f7", 0.3) : (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12))
                    border.width: 1
                    border.color: Skin.rim ?? Qt.rgba(1, 1, 1, 0.11)
                    Text {
                        id: capText
                        anchors.centerIn: parent
                        text: one.modelData
                        color: Skin.ink ?? "#e6e8f0"
                        font.family: Skin.uiFont || "Inter"
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
    }

    component SmallButton: Item {
        id: small
        required property var nav
        property string fkey: ""
        property string glyph: ""
        property string tip: ""
        property string help: ""
        property Item sectionItem: null
        signal pressed()
        width: 34; height: 34
        Rectangle {
            anchors.fill: parent
            radius: 17
            color: mark.hovered ? (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12)) : "transparent"
            Behavior on color { ColorAnimation { duration: 140 } }
        }
        Text {
            anchors.centerIn: parent
            text: small.glyph
            color: Skin.ink2 ?? "#a9b1d6"
            font.family: Skin.iconFont || "Material Symbols Rounded"
            font.pixelSize: 20
        }
        FocusMark {
            id: mark
            anchors.fill: parent
            nav: small.nav
            fkey: small.fkey
            actionKind: "pill"
            tip: small.tip
            help: small.help
            lensRadius: 17
            sectionItem: small.sectionItem
            onActivated: small.pressed()
        }
    }

    component Group: ColumnLayout {
        id: grp
        required property var group
        spacing: 8
        Text {
            Layout.bottomMargin: 2
            text: grp.group.name
            color: Skin.ink2 ?? "#a9b1d6"
            font.family: Skin.uiFont || "Inter"
            font.pixelSize: 12
            font.weight: Font.DemiBold
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.15
        }
        Repeater {
            model: grp.group.rows
            delegate: Item {
                id: row
                required property var modelData
                readonly property string rid: modelData.id
                readonly property bool listening: AtomKeys.catching === rid
                readonly property string words: keysPage.says[rid] || ""
                readonly property var codes: modelData.codes
                Layout.fillWidth: true
                implicitHeight: 58

                Rectangle {
                    anchors.fill: parent
                    radius: 15
                    color: row.listening ? Qt.alpha(Skin.primary ?? "#7aa2f7", 0.2)
                         : rowMark.hovered ? (Skin.glass2 ?? Qt.rgba(1, 1, 1, 0.12)) : (Skin.glass ?? Qt.rgba(1, 1, 1, 0.07))
                    border.width: 1
                    border.color: Skin.rim ?? Qt.rgba(1, 1, 1, 0.11)
                    Behavior on color { ColorAnimation { duration: 180 } }
                }
                FocusMark {
                    id: rowMark
                    anchors.fill: parent
                    nav: keysPage.nav
                    fkey: "k:" + row.rid
                    actionKind: "opt"
                    tip: row.modelData.name
                    help: row.listening ? "Press the new keys. Esc cancels, Backspace leaves it without a key."
                        : row.modelData.waits ? "This key works after you log in again."
                        : row.codes.length > 1 ? "Also " + row.codes.slice(1).map(keysPage.keysOf).join(" and ") + ". Choose it to change the key." : "Choose it to change the key."
                    lensRadius: 15
                    sectionItem: grp
                    onActivated: row.listening ? AtomKeys.stop() : AtomKeys.listen(row.rid, keysPage.nav)

                    SmallButton {
                        id: resetB
                        visible: row.modelData.changed && !row.listening
                        anchors { right: playB.left; verticalCenter: parent.verticalCenter }
                        nav: keysPage.nav
                        fkey: "k:reset:" + row.rid
                        glyph: "restart_alt"
                        tip: "Back to " + (row.modelData.own.length ? keysPage.keysOf(row.modelData.own[0]) : "")
                        help: "The key Atom gives it."
                        sectionItem: grp
                        onPressed: {
                            keysPage.nav.setFocusMark(rowMark, { quiet: true })      // (this button goes with it)
                            AtomKeys.reset(row.rid)
                        }
                    }
                    SmallButton {
                        id: playB
                        visible: !row.listening
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        nav: keysPage.nav
                        fkey: "k:run:" + row.rid
                        glyph: "play_arrow"
                        tip: "Try it"
                        help: "Does what the key does, now."
                        sectionItem: grp
                        onPressed: AtomKeys.run(row.rid)
                    }
                }
                RowLayout {
                    anchors { left: parent.left; right: parent.right; top: parent.top; bottom: parent.bottom; leftMargin: 18; rightMargin: row.listening ? 18 : 82 }
                    spacing: 14
                    Text {
                        Layout.fillWidth: true
                        text: row.modelData.name
                        color: Skin.ink ?? "#e6e8f0"
                        font.family: Skin.uiFont || "Inter"
                        font.pixelSize: 16
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                    Keycaps {
                        visible: row.listening && AtomKeys.held.length > 0
                        words: AtomKeys.held.concat("…")
                        lit: true
                    }
                    Text {
                        visible: row.words !== "" || (row.listening && AtomKeys.held.length === 0)
                        text: row.words || "Press the new keys…"
                        color: Skin.ink ?? "#e6e8f0"
                        font.family: Skin.uiFont || "Inter"
                        font.pixelSize: 14
                        font.weight: Font.Medium
                    }
                    Text {
                        visible: !row.listening && !row.words && row.codes.length === 0
                        text: "No key"
                        color: Skin.ink2 ?? "#a9b1d6"
                        font.family: Skin.uiFont || "Inter"
                        font.pixelSize: 14
                    }
                    Keycaps {
                        visible: !row.listening && !row.words && row.codes.length > 0
                        words: row.codes.length ? AtomKeys.words(row.codes[0]) : []
                        opacity: row.modelData.waits ? 0.5 : 1
                    }
                }
            }
        }
    }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top }
        spacing: 0

        Text {
            Layout.fillWidth: true
            Layout.topMargin: 18
            text: AtomKeys.error || "Meta is the key with the Windows logo. Choose a row and press the keys you'd like instead."
            color: Skin.ink2 ?? "#a9b1d6"
            font.family: Skin.uiFont || "Inter"
            font.pixelSize: 15
            wrapMode: Text.WordWrap
        }

        GridLayout {
            Layout.fillWidth: true
            Layout.topMargin: 26
            columns: keysPage.twoCols ? 2 : 1
            columnSpacing: 26
            rowSpacing: 26

            Repeater {
                model: keysPage.twoCols ? 2 : 1
                delegate: ColumnLayout {
                    id: side
                    required property int index
                    // the first group on the left, the others on the right
                    readonly property var mine: keysPage.twoCols ? (index === 0 ? keysPage.groups.slice(0, 1) : keysPage.groups.slice(1)) : keysPage.groups
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    spacing: 26
                    Repeater {
                        model: side.mine
                        delegate: Group {
                            required property var modelData
                            group: modelData
                            Layout.fillWidth: true
                        }
                    }
                }
            }
        }

        Row {
            visible: AtomKeys.rows.length > 0 || !!AtomKeys.error       // (alone there before the rows come, the highlight would start here)
            Layout.topMargin: 28
            spacing: 12
            AtomPill {
                visible: keysPage.anyChanged
                nav: keysPage.nav
                fkey: "k:resetall"
                glyph: "restart_alt"
                text: "Reset them all"
                takes: "resets"
                help: "Every key as Atom gives it. One that something else uses by now stays there."
                onTriggered: keysPage.nav.askOwn({ title: "Reset all of Atom's keys?", yes: "Reset them", no: "Keep mine",
                                                   body: "Each gets the key Atom gives it. Keys you set for other things stay as they are." },
                                                 () => AtomKeys.reset(""))
            }
            AtomPill {
                nav: keysPage.nav
                fkey: "k:every"
                glyph: "keyboard"
                text: "Every shortcut on this PC"
                help: "KDE's page, with the windows', the apps' and your own"
                onTriggered: keysPage.nav.requestOpenPage("kcm_keys", { stay: false })
            }
        }
    }
}
