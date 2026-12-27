import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import Atom
import Rice
import "../parts"

// The control center (the status island's panel), one mosaic that keeps its places:
//   the header  the battery or the date, then arrange, the clipboard, Game Keeper, settings, power (Head.qml);
//   the mosaic  the wide switches (Wi-Fi and Bluetooth, with their names), the others as labelled circles (Switches.qml: every
//               one an add-on declares), and beside them this screen's brightness and the volume as two tall sliders, each with
//               its way on (the other screens; the sound devices);
//   the extras  only while there's something: what's playing, the apps' volumes (Sound.qml), the room's lights (RoomCard.qml).
//               They come between the header and the mosaic on a bottom taskbar (the sheet grows up: what's learned stays put),
//               under it on a top one; when the screen isn't tall enough, the last two go beside it.
// The light one (kind "quick": Quick settings, or the status island's own setting) is the mosaic with its first three
// circles, and "All controls", which grows it into the whole.
// A switch with more to show, the screens, the sound devices and the pencil's arranging open their own page in place (Page.qml: the
// sheet reshapes around it, as narrow as the page's column: no empty glass either side; the main page, a full width, slides out
// clipped). Esc steps back, then closes; the keys come back to what opened it.
// In a test session (Shell.debug) nothing applies: radios, switches, volumes and brightness only say so ("ATOM control run ...",
// "ATOM control volume ..."): they are the user's REAL ones. (With a stand-in NetworkManager and BlueZ on the test's own bus,
// tools/nested/radios.py, Shell.standInRadios lets those two really run.)
SheetContent {
    id: cc
    readonly property bool light: kind === "quick"
    readonly property real colW: u(470)
    // everything in one column, or the extras beside the mosaic: on the side away from its island, so the mosaic stays put
    readonly property bool wide: extras.any && head.implicitHeight + (music.shows ? music.implicitHeight + main.spacing : 0) + extras.implicitHeight + mosaic.implicitHeight + 2 * main.spacing > maxHeight
    readonly property bool islandLeft: !!Shell.anchor && Shell.anchor.x + Shell.anchor.width / 2 < Screen.virtualX + Screen.width / 2
    readonly property real w: wide ? 2 * colW + u(20) : colW
    property string page: ""                    // "" (main), "screens", "audio", "arrange", or the switch whose page it is
    implicitWidth: page === "" ? w : paged.width
    implicitHeight: page === "" ? main.implicitHeight : paged.fullHeight

    function enter() {
        page = ""
        tip.off()
        switches.fresh()
        switches.enter(light ? switches.wide.concat(switches.rounds) : null)
        if (!light && !Shell.looking) RoomLight.refresh()
        forceActiveFocus()
    }
    // Background Customize previews (Shell.looking) and Quick Settings (light) never watch the Room hub.
    readonly property bool roomWatched: !cc.light && cc.visible && !Shell.looking
    onRoomWatchedChanged: RoomLight.watch("control/" + cc.screenName, cc.roomWatched)
    Component.onCompleted: if (cc.roomWatched) RoomLight.watch("control/" + cc.screenName, true)
    Component.onDestruction: RoomLight.watch("control/" + cc.screenName, false)
    Switches {
        id: switches
        pal: cc.pal; ui: cc.ui
        screenName: cc.screenName
        paged: cc.page
        onAsked: (key, open) => { if (open) cc.page = key; else if (cc.page === key) cc.page = "" }
    }

    // ------------------------------------------------------------------ the keys
    Keys.onPressed: event => {
        if (walk.press(event.key)) event.accepted = true
        else if (event.key === Qt.Key_Escape && page) { page = ""; event.accepted = true }
    }
    function takeKeys(event) { forceActiveFocus(); walk.takeKeys(event) }
    property Item opener: null                  // what opened the page
    onPageChanged: {
        tip.off()
        if (Shell.debug) console.warn("ATOM control page", page || "main")
        const back = page === "" ? opener : null
        opener = page === "" ? null : walk.focusItem
        walk.turn(back)
    }
    // where they start: the first switch; on a page, what's in use, else the first thing to choose
    function start(stops) {
        return page === "" ? stops.find(s => s.stopKind === "tile")
             : stops.find(s => s.stopKind === "row" && s.on) || stops.find(s => s.stopKind !== "button" && s.stopKind !== "field") || stops[2]
    }
    Connections {
        target: walk
        function onFocusItemChanged() { tip.off(); if (walk.keyed && walk.focusItem && walk.focusItem.hint) tip.on(walk.focusItem) }
    }
    onImplicitHeightChanged: walk.relens("key")

    SelectorLayer {             // the focus ring's glow, under the content
        selector: walk.selector
        anchors.fill: parent
        visible: walk.keyed && !!walk.focusItem
        part: "glow"
        glow: C.alpha(cc.pal.primary, 0.3); blur: cc.u(22); spread: cc.u(1)
    }

    // ------------------------------------------------------------------ the main page
    Flickable {
        id: mainView
        anchors.fill: parent
        contentWidth: width
        contentHeight: main.implicitHeight
        interactive: cc.page === "" && contentHeight > height + 1
        clip: interactive
        boundsBehavior: Flickable.StopAtBounds
        visible: main.opacity > 0.01
        Item {
            id: main
            readonly property real spacing: cc.u(12)
            x: Math.round((mainView.width - width) / 2)       // (centred: the sheet narrows round a page as this fades out)
            width: cc.w
            height: implicitHeight
            implicitHeight: Math.max(column.implicitHeight, cc.wide ? extras.implicitHeight : 0)
            visible: opacity > 0.01
            opacity: cc.page === "" ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
            transform: Translate { x: cc.page === "" ? 0 : -cc.u(24); Behavior on x { NumberAnimation { duration: Tokens.slow; easing.type: Tokens.grow } } }

            ColumnLayout {
                id: column
                x: cc.wide && !cc.islandLeft ? cc.w - width : 0        // (beside it, the extras are on the side away from the island)
                y: cc.fromTop ? 0 : main.height - height
                width: cc.colW
                spacing: main.spacing

                Head {
                    id: head
                    Layout.fillWidth: true
                    pal: cc.pal; ui: cc.ui
                    buttons: (cc.light ? [] : [{ glyph: "edit", tip: "Arrange", act: "arrange" }, { glyph: "content_paste", tip: "Clipboard", act: "clipboard" }])
                             .concat(!cc.light && Prefs.moduleEnabled("gamekeeper") ? [{ glyph: "sports_esports", tip: "Game Keeper", act: "gamekeeper" }] : [])
                             .concat([{ glyph: "settings", tip: "Settings", act: "settings" }, { glyph: "power_settings_new", tip: "Power", act: "power" }])
                    onHinted: (b, on) => on ? tip.on(b) : tip.off(b)
                    onPressed: act => {
                        if (act === "arrange") cc.page = act
                        else if (act === "settings") Shell.settings("")
                        else Shell.open(act, cc.screenName, Shell.anchor)
                    }
                }
                Item { id: musicBefore; visible: music.shows && !cc.fromTop; Layout.fillWidth: true; implicitHeight: music.implicitHeight }
                Item { id: extrasBefore; visible: extras.any && !cc.wide && !cc.fromTop; Layout.fillWidth: true; implicitHeight: extras.implicitHeight }

                // the mosaic: what you came for, always in the same places
                RowLayout {
                    id: mosaic
                    Layout.fillWidth: true
                    spacing: cc.u(8)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: cc.u(8)
                        ColumnLayout {
                            readonly property int stopCol: 0
                            Layout.fillWidth: true
                            visible: switches.wide.length > 0
                            spacing: cc.u(8)
                            Repeater {
                                model: switches.wide
                                Tile {
                                    required property string modelData
                                    readonly property ControlSwitch s: switches.made[modelData] || null
                                    Layout.fillWidth: true
                                    pal: cc.pal; ui: cc.ui
                                    icon: s ? s.icon : ""
                                    label: s ? s.label : ""
                                    sub: s ? s.sub : ""
                                    on: !!s && s.on
                                    busy: !!s && s.busy
                                    more: !!s && !!s.page
                                    onToggled: s.press()
                                    onOpened: s.show()
                                }
                            }
                        }
                        Rectangle {     // the other switches
                            id: others
                            readonly property int stopCol: 0
                            readonly property var shown: cc.light ? switches.rounds.slice(0, 3) : switches.rounds
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: shown.length > 0
                            implicitHeight: circles.implicitHeight + 2 * cc.u(13)
                            radius: cc.u(18)
                            color: C.alpha(cc.pal.fg, cc.pal.light ? 0.05 : 0.035)
                            border.width: 1
                            border.color: C.alpha(cc.pal.edge, Tokens.alpha.outline)
                            GridLayout {
                                id: circles
                                anchors { left: parent.left; right: parent.right; margins: cc.u(6); verticalCenter: parent.verticalCenter }
                                columns: 3
                                uniformCellWidths: true
                                rowSpacing: cc.u(11)
                                columnSpacing: cc.u(2)
                                Repeater {
                                    model: others.shown
                                    Round {
                                        required property string modelData
                                        readonly property ControlSwitch s: switches.made[modelData] || null
                                        Layout.fillWidth: true
                                        pal: cc.pal; ui: cc.ui
                                        icon: s ? s.icon : ""
                                        label: s ? s.label : ""
                                        on: !!s && s.on
                                        more: !!s && !!s.page
                                        busy: !!s && s.busy
                                        onToggled: s.press()
                                        onOpened: s.show()
                                    }
                                }
                            }
                        }
                    }
                    ColumnLayout {      // this screen's brightness
                        readonly property int stopCol: 1
                        visible: screens.usable
                        Layout.fillHeight: true
                        Layout.preferredWidth: cc.u(70); Layout.maximumWidth: cc.u(70)
                        spacing: cc.u(8)
                        Pillar {
                            id: bright
                            Layout.fillWidth: true; Layout.fillHeight: true
                            pal: cc.pal; ui: cc.ui
                            name: "Brightness"
                            level: screens.mine
                            icon: "brightness_6"
                            grabbed: walk.grabbed === bright
                            onHoveredChanged: hovered ? tip.on(bright) : tip.off(bright)
                        }
                        Push {
                            visible: !cc.light && screens.count > 1
                            Layout.fillWidth: true
                            small: true
                            pal: cc.pal; ui: cc.ui
                            text: "Screens"
                            onClicked: cc.page = "screens"
                        }
                    }
                    ColumnLayout {      // the volume
                        readonly property int stopCol: 2
                        Layout.fillHeight: true
                        Layout.preferredWidth: cc.u(70); Layout.maximumWidth: cc.u(70)
                        spacing: cc.u(8)
                        Pillar {
                            id: volume
                            Layout.fillWidth: true; Layout.fillHeight: true
                            pal: cc.pal; ui: cc.ui
                            name: "Volume"
                            level: sound.sink ? sound.output : null
                            icon: sound.volIcon(sound.sink)
                            none: "No output device"
                            grabbed: walk.grabbed === volume
                            onHoveredChanged: hovered ? tip.on(volume) : tip.off(volume)
                        }
                        Push {
                            visible: !cc.light
                            Layout.fillWidth: true
                            small: true
                            pal: cc.pal; ui: cc.ui
                            text: "Devices"
                            onClicked: cc.page = "audio"
                        }
                    }
                }
                Item { id: musicAfter; visible: music.shows && cc.fromTop; Layout.fillWidth: true; implicitHeight: music.implicitHeight }
                Item { id: extrasAfter; visible: extras.any && !cc.wide && cc.fromTop; Layout.fillWidth: true; implicitHeight: extras.implicitHeight }

                // the light one's way on: the same sheet grows into the whole control center
                Push {
                    id: all
                    readonly property int stopCol: -1
                    visible: cc.light
                    Layout.fillWidth: true
                    pal: cc.pal; ui: cc.ui
                    text: "All controls"
                    icon: "open_in_full"
                    onClicked: Shell.open("control", cc.screenName, Shell.anchor, { from: "quick" })
                    Timer {     // (the nested tests click it: where it sits once the sheet has settled)
                        running: Shell.debug && cc.light; interval: 1200
                        onTriggered: { const q = Shell.rectOf(all, 0, 0, all.width, all.height); console.warn("ATOM control button all at", Math.round(q.x + q.width / 2), Math.round(q.y + q.height / 2)) }
                    }
                }
            }

            MusicCard {
                id: music
                readonly property bool shows: !cc.light && playing
                parent: cc.fromTop ? musicAfter : musicBefore
                width: cc.colW; height: implicitHeight
                visible: shows
                pal: cc.pal; ui: cc.ui
            }
            ColumnLayout {      // (in their place in the column, or beside it)
                id: extras
                readonly property bool any: !cc.light && (sound.busy || RoomLight.present)
                parent: cc.wide ? main : cc.fromTop ? extrasAfter : extrasBefore
                visible: any
                x: cc.wide && cc.islandLeft ? cc.w - width : 0
                y: cc.wide && !cc.fromTop ? main.height - height : 0
                width: cc.colW
                spacing: cc.u(12)
                Sound {
                    id: sound
                    readonly property int stopCol: -1
                    visible: busy
                    Layout.fillWidth: true
                    pal: cc.pal; ui: cc.ui
                    dry: Shell.debug
                    focusItem: walk.focusItem
                }
                RoomCard {
                    visible: RoomLight.present
                    Layout.fillWidth: true
                    pal: cc.pal; ui: cc.ui
                    focusItem: walk.focusItem
                    onActionClicked: Shell.open("room", cc.screenName, Shell.anchor)
                }
            }
        }
    }

    // ------------------------------------------------------------------ the pages
    Page {
        id: paged
        readonly property var own: ({ screens: ["Screens", "kcm_kscreen"], audio: ["Sound devices", "kcm_pulseaudio"], arrange: ["Arrange", ""] })
        readonly property ControlSwitch of: switches.made[at] || null
        x: Math.round((cc.width - width) / 2)
        width: cc.u(430)
        height: cc.height
        pal: cc.pal; ui: cc.ui
        open: cc.page
        title: own[at] ? own[at][0] : of ? of.title : ""
        settings: own[at] ? own[at][1] : of ? of.settings : ""
        onBack: cc.page = ""
        onHinted: (b, on) => on ? tip.on(b) : tip.off(b)

        Loader {
            visible: !!item
            Layout.fillWidth: true
            sourceComponent: paged.of ? paged.of.page : null
        }
        Screens {       // every screen's brightness (this screen's is the main page's tall slider too)
            id: screens
            visible: paged.at === "screens"
            Layout.fillWidth: true
            pal: cc.pal; ui: cc.ui
            screenName: cc.screenName
            dry: Shell.debug
            focusItem: walk.focusItem
        }
        Loader {
            visible: active
            active: paged.at === "audio"
            Layout.fillWidth: true
            sourceComponent: SoundPage { pal: cc.pal; ui: cc.ui; of: sound; focusItem: walk.focusItem }
        }
        Loader {
            visible: active
            active: paged.at === "arrange"
            Layout.fillWidth: true
            sourceComponent: Arrange {
                pal: cc.pal; ui: cc.ui
                items: switches.rows()
                grabbed: walk.grabbed
                keyed: walk.keyed
                onOrder: ids => switches.arrange({ order: ids })
                onShow: (id, on) => switches.show(id, on)
                onReset: switches.arrange({ order: [], hidden: [] })
            }
        }
    }

    Tip { id: tip; pal: cc.pal; ui: cc.ui; log: "control" }
    Walker {                    // (its ring, over everything)
        id: walk
        anchors.fill: parent
        page: cc.page === "" ? main : paged
        view: cc.page === "" ? mainView : paged.view
        pal: cc.pal; ui: cc.ui
        log: "control"
        first: () => cc.start(stops())
    }
}
