import QtQuick
import QtQuick.Effects
import org.kde.plasma.workspace.dbus as DBus
import org.kde.taskmanager as TaskManager
import Atom
import Rice

// Game Keeper outside games (Shell kind "gamekeeper", on the sheet; the Atom lab's side panel, studies/gamekeeper.html
// v3): the game to continue (the one played last, its art, the last session Game Keeper logged), the others played
// lately with what Game Keeper does for each, Game Keeper's notices, the controller's mode (Automatic / Desktop /
// Game, kept in settings.json as Settings' Game Keeper page does) and a way to Settings. Opened from the Control
// Center's controller button for now (the taskbar rework will give it its own place). Data: `gamekeeper panel
// --json` (atom/gamekeeper/ui.py) and the controller daemon's Status. Keys (and the pad, in desktop mode): Up/Down
// walk it, Left/Right the modes, Enter picks, Esc closes.
FocusScope {
    id: gk
    property RicePalette ricePalette: null
    property string screenName: ""
    property real ui: 1
    property string kind: ""
    property var args: ({})
    readonly property RicePalette pal: ricePalette
    function u(n) { return Math.round(n * ui) }
    readonly property color ink: C.alpha(pal.fg, 0.07)
    readonly property color ink2: C.alpha(pal.fg, 0.13)
    readonly property color rim: C.alpha(pal.fg, 0.11)
    readonly property color lens: C.mix(pal.fg, pal.primary, 0.12)
    readonly property string root: sh.home + "/.config/plasma-rice"

    implicitWidth: u(560)
    implicitHeight: col.implicitHeight

    // ------------------------------------------------------------------ data
    property var info: ({})                     // gamekeeper panel --json
    property var padState: null                 // the daemon's Status (null: not running)
    readonly property var games: info.games || []
    readonly property var cont: games.length ? games[0] : null
    readonly property var rest: games.slice(1, 5)
    readonly property var notes: (info.notices || []).slice(0, 3)
    readonly property string padName: padState && padState.pads && padState.pads.length ? padState.pads[0].name : ""
    readonly property string modeSaved: { const p = Prefs.value.pad || {}; const m = String(p.mode || "auto"); return m === "desktop" || m === "game" ? m : "auto" }
    property string modeNow: modeSaved
    onModeSavedChanged: modeNow = modeSaved

    function enter() {
        sel = 0
        modeNow = modeSaved
        sh.exec("gkpanel", [root + "/bin/gamekeeper", "panel", "--json"])
        const r = DBus.SessionBus.asyncCall({ service: "org.viviatech.AtomPad", path: "/Pad", iface: "org.viviatech.AtomPad",
                                              member: "Status", arguments: [] })
        r.finished.connect(() => {
            let v = r.isError ? null : r.value
            if (v && typeof v === "object" && "value" in v) v = v.value
            try { gk.padState = v ? JSON.parse(String(v)) : null } catch (e) { gk.padState = null }
            r.destroy()
        })
        forceActiveFocus()
    }
    RiceShell {
        id: sh
        onNewData: (source, d) => {
            if (source.indexOf("#gkpanel") >= 0) {
                if (Shell.debug) console.warn("ATOM gamekeeper panel data", String(d["stdout"] || "").length, "bytes", String(d["stderr"] || "").slice(-300))
                try { gk.info = JSON.parse(d["stdout"] || "{}") || {} } catch (e) { console.warn("ATOM gamekeeper panel: bad data", e) }
            }
            disconnectSource(source)
        }
    }
    function file(p) { return p ? "file://" + p : "" }
    onInfoChanged: if (Shell.debug) console.warn("ATOM gamekeeper panel games", (info.games || []).length, "notices", (info.notices || []).length)
    onSelChanged: if (Shell.debug) console.warn("ATOM gamekeeper sel", sel)

    // ------------------------------------------------------------------ what it does
    function play(g) {
        if (!g) return
        Shell.close()
        if (g.running) {        // (its window: Proton games are steam_app_<id>)
            const R = TaskManager.AbstractTasksModel, t = Windows.tasks
            for (let i = 0; i < t.count; i++) {
                const idx = t.index(i, 0)
                if (t.data(idx, R.IsWindow) === true && String(t.data(idx, R.AppId) || "").toLowerCase() === "steam_app_" + g.appid) {
                    t.requestActivate(idx)
                    return
                }
            }
        }
        if (Shell.debug) { console.warn("ATOM gamekeeper run play", g.appid); return }
        sh.exec("gkplay", ["xdg-open", "steam://rungameid/" + g.appid])
    }
    function setMode(m) {
        modeNow = m
        if (Shell.debug) { console.warn("ATOM gamekeeper run mode", m); return }
        sh.exec("gkmode", ["python3", root + "/bin/pad.py", "mode", m, "--save"])
    }
    function openSettings() {
        Shell.close()
        if (Shell.debug) { console.warn("ATOM gamekeeper run settings"); return }
        sh.exec("settings", [root + "/bin/systemsettings", "atom_pad"])     // Atom's settings router
    }

    // ------------------------------------------------------------------ focus: one list, in reading order
    // [continue?] [games...] [notices...] [mode x3] [settings]
    readonly property int nCont: cont ? 1 : 0
    readonly property int firstGame: nCont
    readonly property int firstNote: firstGame + rest.length
    readonly property int firstMode: firstNote + notes.length
    readonly property int settingsAt: firstMode + 3
    property int sel: 0
    readonly property var modes: [["sports_esports", "Automatic", "auto"], ["mouse", "Desktop", "desktop"], ["stadia_controller", "Game", "game"]]
    function pick() {
        if (sel < firstGame) play(cont)
        else if (sel < firstNote) play(rest[sel - firstGame])
        else if (sel < firstMode) return
        else if (sel < settingsAt) setMode(modes[sel - firstMode][2])
        else openSettings()
    }
    Keys.onPressed: event => {
        const k = event.key
        const inModes = sel >= firstMode && sel < settingsAt
        if (k === Qt.Key_Down) sel = inModes ? settingsAt : Math.min(settingsAt, sel + 1)
        else if (k === Qt.Key_Up) sel = sel === settingsAt ? firstMode + Math.max(0, modes.findIndex(m => m[2] === modeNow)) : inModes ? Math.max(0, firstMode - 1) : Math.max(0, sel - 1)
        else if (k === Qt.Key_Right && inModes) sel = Math.min(settingsAt - 1, sel + 1)
        else if (k === Qt.Key_Left && inModes) sel = Math.max(firstMode, sel - 1)
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) pick()
        else return
        event.accepted = true
    }

    // ------------------------------------------------------------------ the look
    // (inline components see no ids of this file: they get the panel as `k`)
    component Cap: Text {
        required property Item k
        color: k.pal.fgDim
        font.family: Tokens.font.ui
        font.weight: Font.DemiBold
        font.pixelSize: k.u(11.5)
        font.letterSpacing: 1.2 * k.ui
        topPadding: k.u(24)
        bottomPadding: k.u(11)
        leftPadding: k.u(4)
    }
    component Ring: Rectangle {     // the focus: a ring over the item (set `on`)
        required property Item k
        property bool on: false
        property real r: k.u(18)
        anchors.fill: parent
        anchors.margins: -k.u(2.5)
        radius: r + k.u(2.5)
        color: "transparent"
        border.width: Math.max(2, k.u(2.5))
        border.color: k.lens
        opacity: on ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tokens.ms(170) } }
    }

    Column {
        id: col
        width: gk.width

        // the head
        Row {
            width: parent.width
            spacing: gk.u(14)
            Rectangle {
                id: jewel
                anchors.verticalCenter: parent.verticalCenter
                width: gk.u(32); height: width; radius: width / 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: gk.pal.primary }
                    GradientStop { position: 1; color: gk.pal.tertiary }
                }
            }
            Text {
                id: head
                anchors.verticalCenter: parent.verticalCenter
                text: "Game Keeper"
                color: gk.pal.fg
                font.family: Tokens.font.display
                font.weight: Font.DemiBold
                font.pixelSize: gk.u(26)
                font.letterSpacing: -0.3 * gk.ui
            }
            Item { width: Math.max(0, parent.width - jewel.width - head.implicitWidth - padChip.width - 3 * gk.u(14)); height: 1 }
            Rectangle {
                id: padChip
                anchors.verticalCenter: parent.verticalCenter
                width: padRow.implicitWidth + 2 * gk.u(13)
                height: gk.u(32)
                radius: height / 2
                color: gk.ink
                border.width: 1
                border.color: gk.rim
                Row {
                    id: padRow
                    anchors.centerIn: parent
                    spacing: gk.u(7)
                    Text { anchors.verticalCenter: parent.verticalCenter; text: "sports_esports"; color: gk.pal.fgDim
                           font.family: Tokens.font.icons; font.pixelSize: gk.u(17) }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: gk.padName ? gk.padName.replace(/^Microsoft /, "") : gk.padState ? "No controller" : "Controller off"
                        color: gk.pal.fg
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, gk.u(220))
                        font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: gk.u(13)
                    }
                }
            }
        }

        // the game to continue
        Cap { k: gk; text: "CONTINUE"; visible: !!gk.cont }
        Item {
            id: contCard
            visible: !!gk.cont
            width: parent.width
            height: visible ? gk.u(200) : 0
            Ring { k: gk; on: gk.sel === 0 && !!gk.cont; r: gk.u(22) }
            Item {
                id: contArt
                anchors.fill: parent
                visible: false
                layer.enabled: true
                Rectangle { anchors.fill: parent; color: C.alpha(gk.pal.surfaceLowest, 0.6) }
                Image {
                    id: contImg
                    source: gk.cont ? gk.file(gk.cont.art.hero || gk.cont.art.header) : ""
                    asynchronous: true
                    cache: true
                    retainWhileLoading: true
                    sourceSize.width: Math.round(contArt.width * 1.6)
                    readonly property real s: implicitWidth > 0 ? Math.max(contArt.width / implicitWidth, contArt.height / implicitHeight) : 1
                    width: implicitWidth * s; height: implicitHeight * s
                    x: (contArt.width - width) * 0.4; y: (contArt.height - height) * 0.3
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.25; color: "transparent" }
                        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.72) }
                    }
                }
            }
            Rectangle { id: contMask; anchors.fill: parent; radius: gk.u(22); visible: false; layer.enabled: true }
            MultiEffect { anchors.fill: parent; source: contArt; maskEnabled: true; maskSource: contMask; autoPaddingEnabled: false }
            Column {
                anchors { left: parent.left; leftMargin: gk.u(22); right: playPill.left; rightMargin: gk.u(14); bottom: parent.bottom; bottomMargin: gk.u(20) }
                spacing: gk.u(7)
                Text {
                    width: parent.width
                    text: gk.cont ? gk.cont.name : ""
                    color: "white"
                    elide: Text.ElideRight
                    font.family: Tokens.font.display; font.weight: Font.DemiBold; font.pixelSize: gk.u(30); font.letterSpacing: -0.4 * gk.ui
                }
                Text {
                    width: parent.width
                    text: gk.cont ? [gk.cont.when, gk.cont.last, gk.cont.tag === "Own cache" ? "its own shader cache" : ""].filter(x => x).join(" · ") : ""
                    color: Qt.rgba(1, 1, 1, 0.78)
                    elide: Text.ElideRight
                    font.family: Tokens.font.ui; font.pixelSize: gk.u(13.5)
                }
            }
            Rectangle {
                id: playPill
                anchors { right: parent.right; rightMargin: gk.u(20); bottom: parent.bottom; bottomMargin: gk.u(20) }
                width: playRow.implicitWidth + 2 * gk.u(18)
                height: gk.u(42)
                radius: height / 2
                color: "white"
                Row {
                    id: playRow
                    anchors.centerIn: parent
                    spacing: gk.u(8)
                    Text { anchors.verticalCenter: parent.verticalCenter; text: gk.cont && gk.cont.running ? "open_in_full" : "play_arrow"
                           color: "black"; font.family: Tokens.font.icons; font.pixelSize: gk.u(20) }
                    Text { anchors.verticalCenter: parent.verticalCenter; text: gk.cont && gk.cont.running ? "Show it" : "Play"
                           color: "black"; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gk.u(14.5) }
                }
            }
            MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onEntered: gk.sel = 0; onClicked: gk.play(gk.cont) }
        }

        // the others played lately
        Cap { k: gk; text: "YOUR GAMES"; visible: gk.rest.length > 0 }
        Repeater {
            model: gk.rest
            delegate: Item {
                id: grow
                required property var modelData
                required property int index
                readonly property int at: gk.firstGame + index
                width: col.width
                height: gk.u(70)
                Rectangle { anchors.fill: parent; radius: gk.u(18); color: gk.sel === grow.at ? gk.ink2 : "transparent"
                            Behavior on color { ColorAnimation { duration: Tokens.ms(170) } } }
                Ring { k: gk; on: gk.sel === grow.at }
                Item {
                    id: thumb
                    x: gk.u(8); anchors.verticalCenter: parent.verticalCenter
                    width: gk.u(118); height: gk.u(55)
                    Image {
                        id: thumbImg
                        anchors.fill: parent
                        visible: false
                        source: gk.file(grow.modelData.art.header || grow.modelData.art.hero)
                        asynchronous: true
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: Math.round(width * 2)
                    }
                    Rectangle { id: thumbMask; anchors.fill: parent; radius: gk.u(11); visible: false; layer.enabled: true }
                    Rectangle { anchors.fill: parent; radius: gk.u(11); color: gk.ink; visible: thumbImg.status !== Image.Ready }
                    MultiEffect { anchors.fill: parent; source: thumbImg; maskEnabled: true; maskSource: thumbMask; autoPaddingEnabled: false
                                  visible: thumbImg.status === Image.Ready }
                }
                Column {
                    anchors { left: thumb.right; leftMargin: gk.u(16); right: tag.left; rightMargin: gk.u(10); verticalCenter: parent.verticalCenter }
                    spacing: gk.u(4)
                    Text { width: parent.width; text: grow.modelData.name; color: gk.pal.fg; elide: Text.ElideRight
                           font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gk.u(15.5) }
                    Text { width: parent.width; text: [grow.modelData.when, grow.modelData.state].filter(x => x).join(" · ")
                           color: gk.pal.fgDim; elide: Text.ElideRight; font.family: Tokens.font.ui; font.pixelSize: gk.u(13) }
                }
                Rectangle {
                    id: tag
                    anchors { right: parent.right; rightMargin: gk.u(12); verticalCenter: parent.verticalCenter }
                    visible: !!grow.modelData.tag
                    width: visible ? tagText.implicitWidth + 2 * gk.u(11) : 0
                    height: gk.u(28)
                    radius: height / 2
                    color: gk.ink
                    Text { id: tagText; anchors.centerIn: parent; text: grow.modelData.tag || ""; color: gk.pal.fgDim
                           font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: gk.u(12.5) }
                }
                MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onEntered: gk.sel = grow.at; onClicked: gk.play(grow.modelData) }
            }
        }

        // what Game Keeper said
        Cap { k: gk; text: "NOTICES"; visible: gk.notes.length > 0 }
        Repeater {
            model: gk.notes
            delegate: Item {
                id: nrow
                required property var modelData
                required property int index
                readonly property int at: gk.firstNote + index
                width: col.width
                height: nText.implicitHeight + 2 * gk.u(11)
                Rectangle { anchors.fill: parent; radius: gk.u(16); color: gk.sel === nrow.at ? gk.ink2 : "transparent" }
                Ring { k: gk; on: gk.sel === nrow.at; r: gk.u(16) }
                Text {
                    id: nIcon
                    x: gk.u(14); y: gk.u(12)
                    text: nrow.modelData.icon || "info"
                    color: gk.pal.primary
                    font.family: Tokens.font.icons
                    font.pixelSize: gk.u(21)
                }
                Column {
                    id: nText
                    anchors { left: nIcon.right; leftMargin: gk.u(14); right: parent.right; rightMargin: gk.u(14) }
                    y: gk.u(11)
                    spacing: gk.u(3)
                    Text { width: parent.width; text: nrow.modelData.title; color: gk.pal.fg; wrapMode: Text.Wrap
                           font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gk.u(14.5) }
                    Text { width: parent.width; text: nrow.modelData.body; color: gk.pal.fgDim; wrapMode: Text.Wrap; maximumLineCount: 2
                           elide: Text.ElideRight; font.family: Tokens.font.ui; font.pixelSize: gk.u(13) }
                }
                MouseArea { anchors.fill: parent; hoverEnabled: true; onEntered: gk.sel = nrow.at }
            }
        }

        // the controller
        Cap { k: gk; text: "CONTROLLER" }
        Row {
            spacing: gk.u(10)
            leftPadding: gk.u(4)
            Repeater {
                model: gk.modes
                delegate: Rectangle {
                    id: mode
                    required property var modelData
                    required property int index
                    readonly property bool chosen: gk.modeNow === modelData[2]
                    readonly property int at: gk.firstMode + index
                    width: modeRow.implicitWidth + 2 * gk.u(17)
                    height: gk.u(40)
                    radius: height / 2
                    color: chosen ? gk.pal.fg : gk.ink
                    border.width: chosen ? 0 : 1
                    border.color: gk.rim
                    Behavior on color { ColorAnimation { duration: Tokens.ms(200) } }
                    Ring { k: gk; on: gk.sel === mode.at; r: gk.u(20) }
                    Row {
                        id: modeRow
                        anchors.centerIn: parent
                        spacing: gk.u(8)
                        Text { anchors.verticalCenter: parent.verticalCenter; text: mode.modelData[0]; color: mode.chosen ? gk.pal.surfaceLowest : gk.pal.fg
                               font.family: Tokens.font.icons; font.pixelSize: gk.u(18) }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: mode.modelData[1]; color: mode.chosen ? gk.pal.surfaceLowest : gk.pal.fg
                               font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gk.u(14) }
                    }
                    MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onEntered: gk.sel = mode.at; onClicked: gk.setMode(mode.modelData[2]) }
                }
            }
        }
        Text {
            width: parent.width - gk.u(8)
            x: gk.u(6)
            topPadding: gk.u(11)
            text: gk.modeNow === "auto" ? "In a game, hold Guide for the game menu: the pointer, your windows, closing a game that froze."
                : gk.modeNow === "desktop" ? "The controller drives the desktop everywhere, games too. Hold View and Menu to give a game its buttons."
                : "The controller is left to whatever window is in front. Hold View and Menu to get the pointer back for one."
            color: gk.pal.fgDim
            wrapMode: Text.Wrap
            font.family: Tokens.font.ui
            font.pixelSize: gk.u(13)
            lineHeight: 1.1
        }

        // Settings
        Item { width: 1; height: gk.u(20) }
        Rectangle {
            id: setPill
            width: setRow.implicitWidth + 2 * gk.u(18)
            height: gk.u(42)
            radius: height / 2
            color: gk.sel === gk.settingsAt ? gk.ink2 : gk.ink
            border.width: 1
            border.color: gk.rim
            Ring { k: gk; on: gk.sel === gk.settingsAt; r: gk.u(21) }
            Row {
                id: setRow
                anchors.centerIn: parent
                spacing: gk.u(8)
                Text { anchors.verticalCenter: parent.verticalCenter; text: "settings"; color: gk.pal.fg; font.family: Tokens.font.icons; font.pixelSize: gk.u(19) }
                Text { anchors.verticalCenter: parent.verticalCenter; text: "Settings"; color: gk.pal.fg
                       font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gk.u(14.5) }
            }
            MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onEntered: gk.sel = gk.settingsAt; onClicked: gk.openSettings() }
        }
    }
}
