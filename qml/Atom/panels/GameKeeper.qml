import QtQuick
import QtQuick.Effects
import org.kde.plasma.workspace.dbus as DBus
import org.kde.taskmanager as TaskManager
import Atom
import Rice
import "parts"

// Game Keeper outside games (Shell kind "gamekeeper", on the sheet; the Atom lab's side panel, studies/gamekeeper.html
// v3): the game to continue (the one played last, its art, the last session Game Keeper logged), the others played
// lately, each with the switch that lets Game Keeper tune it (it waits for Steam to close), Game Keeper's notices with
// what they offer ("Fix it", "Undo"), the controller's mode (Automatic / Desktop / Game, kept in settings.json as
// Settings' Game Keeper page does) and a way to Settings. Where the sheet has no room for all of it, the middle
// scrolls: the head, the controller and its hint stay whole. Opened from the Control Center's controller button for
// now (the taskbar rework will give it its own place). Data: `gamekeeper panel --json` (atom/gamekeeper/ui.py) and the
// controller daemon's Status. Keys (and the pad, in desktop mode): Up/Down walk it, Right a game's switch (Left back),
// Left/Right the modes, Enter picks, Esc closes.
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

    property real maxHeight: 100000             // the room the sheet has (Sheet.qml sets it)
    readonly property real middle: Math.min(col.implicitHeight, Math.max(u(120), maxHeight - headH - foot.implicitHeight))
    implicitWidth: u(560)
    readonly property real headH: headRow.height + u(8)
    implicitHeight: headH + middle + foot.implicitHeight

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

    function load() { sh.exec("gkpanel", [root + "/bin/gamekeeper", "panel", "--json"]) }
    function enter() {
        sel = 0; atSwitch = false; rested = Qt.point(-1, -1)
        view.contentY = 0
        said = {}
        modeNow = modeSaved
        load()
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
            const ran = /#gk(tune|undo)-(.*)$/.exec(source)
            if (source.indexOf("#gkpanel") >= 0) {
                if (Shell.debug) console.warn("ATOM gamekeeper panel data", String(d["stdout"] || "").length, "bytes", String(d["stderr"] || "").slice(-300))
                try { gk.info = JSON.parse(d["stdout"] || "{}") || {} } catch (e) { console.warn("ATOM gamekeeper panel: bad data", e) }
                gk.asked = {}
            } else if (ran) {
                if (Number(d["exit code"])) gk.say(ran[1] === "tune" ? ran[2] : "undo", String(d["stderr"] || "").trim().split("\n").pop() || "That didn't work")
                gk.load()
            }
            disconnectSource(source)
        }
    }
    function file(p) { return p ? "file://" + p : "" }
    onInfoChanged: if (Shell.debug) console.warn("ATOM gamekeeper panel games", (info.games || []).length, "notices", (info.notices || []).length)
    onSelChanged: { if (Shell.debug) console.warn("ATOM gamekeeper sel", sel); Reader.say(gk, spoken()) }
    onAtSwitchChanged: { if (Shell.debug) console.warn("ATOM gamekeeper switch", atSwitch, "of", sel); Reader.say(gk, spoken()) }
    // for a screen reader: what the focus is on
    function spoken() {
        const g = sel < firstGame ? cont : rest[sel - firstGame], n = notes[sel - firstNote]
        return selGame ? !g ? "" : atSwitch ? "Let Game Keeper tune " + g.name + ", switch, " + (tuned(g) ? "on" : "off") : g.name + ", " + (g.running ? "show it" : "play") + ", " + stateOf(g)
             : sel < firstMode ? n.title + ", " + n.body
             : sel < settingsAt ? "Controller: " + modes[sel - firstMode][1] + (modes[sel - firstMode][2] === modeNow ? ", chosen" : "") : "Settings, button"
    }

    // what a switch or a button was just asked, until the data says it: appid -> tuned or not; and what went wrong with
    // one: appid (or "undo") -> words
    property var asked: ({})
    property var said: ({})
    function say(key, words) { const o = Object.assign({}, said); o[key] = words; said = o }
    function tuned(g) { return asked[g.appid] !== undefined ? asked[g.appid] : g.tuned === true }
    function stateOf(g) { return said[g.appid] || (g.can === false ? "Start it once from Steam to have it tuned" : asked[g.appid] !== undefined && asked[g.appid] !== g.tuned ? (asked[g.appid] ? "Tuning…" : "Putting it back…") : g.state || "") }

    // ------------------------------------------------------------------ what it does
    function tune(appid, on) {
        const a = Object.assign({}, asked); a[appid] = on; asked = a
        say(appid, "")
        if (Shell.debug) { console.warn("ATOM gamekeeper run tune", appid, on ? "on" : "off"); return }
        sh.exec("gktune-" + appid, [root + "/bin/gamekeeper", "tune", appid, on ? "on" : "off"])
    }
    function flip(g) { if (g && g.can !== false) tune(g.appid, !tuned(g)) }
    function act(n) {
        if (!n || !n.action || !n.action.do) return
        if (n.action.do === "tune") { if (asked[n.appid] === undefined) tune(n.appid, true); return }
        say("undo", "")
        if (Shell.debug) { console.warn("ATOM gamekeeper run", n.action.do); return }
        sh.exec("gkundo-", [root + "/bin/gamekeeper", "rollback"])
    }
    function play(g) {
        if (!g) return
        Shell.close()
        if (g.running) {        // (its window: Proton games are steam_app_<id>)
            const R = TaskManager.AbstractTasksModel, t = Windows.tasks
            for (let i = 0; i < t.count; i++) {
                const idx = t.index(i, 0)
                if (t.data(idx, R.IsWindow) === true && String(t.data(idx, R.AppId) || "").toLowerCase() === "steam_app_" + g.appid) {
                    Windows.bringUp(idx)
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
    property bool atSwitch: false               // the focus is on that game's switch, not on the game
    readonly property bool selGame: sel < firstNote
    function go(at) { sel = Math.max(0, Math.min(settingsAt, at)); if (!selGame) atSwitch = false; Qt.callLater(reveal) }
    // (the pointer: a game, or its switch)
    // Only a pointer that moved takes the focus: not one that rests while the list scrolls under it, or the sheet grows
    property point rested: Qt.point(-1, -1)
    function point(at, sw, area, m) {
        const p = area.mapToGlobal(m.x, m.y), first = rested.x < 0
        if (Math.abs(p.x - rested.x) + Math.abs(p.y - rested.y) < 1) return
        rested = p
        if (first) return
        sel = at; atSwitch = sw === true
    }
    function reveal() {
        const it = sel < firstGame ? contCard : sel < firstNote ? gameRows.itemAt(sel - firstGame) : sel < firstMode ? noteRows.itemAt(sel - firstNote) : null
        if (!it || !view.interactive) return
        const g = u(sel === 0 ? 60 : 10), y = it.mapToItem(col, 0, 0).y
        view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, Math.max(y + it.height + g - view.height, Math.min(view.contentY, y - g))))
    }
    readonly property var modes: [["sports_esports", "Automatic", "auto"], ["mouse", "Desktop", "desktop"], ["stadia_controller", "Game", "game"]]
    function pick() {
        const g = sel < firstGame ? cont : rest[sel - firstGame]
        if (selGame) { if (atSwitch) flip(g); else play(g) }
        else if (sel < firstMode) act(notes[sel - firstNote])
        else if (sel < settingsAt) setMode(modes[sel - firstMode][2])
        else openSettings()
    }
    Keys.onPressed: event => {
        const k = event.key
        const inModes = sel >= firstMode && sel < settingsAt
        const mode0 = firstMode + Math.max(0, modes.findIndex(m => m[2] === modeNow))
        if (k === Qt.Key_Down) go(inModes ? settingsAt : sel + 1 === firstMode ? mode0 : sel + 1)
        else if (k === Qt.Key_Up) go(sel === settingsAt ? mode0 : inModes ? firstMode - 1 : sel - 1)
        else if (k === Qt.Key_Right && inModes) go(Math.min(settingsAt - 1, sel + 1))
        else if (k === Qt.Key_Left && inModes) go(Math.max(firstMode, sel - 1))
        else if ((k === Qt.Key_Right || k === Qt.Key_Left) && selGame) atSwitch = k === Qt.Key_Right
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

        // the head
        Row {
            id: headRow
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

    Flickable {
      id: view
      readonly property real rim: gk.u(6)       // (room for the focus ring's sides: it clips when it scrolls)
      x: -rim; y: gk.headH
      width: gk.width + 2 * rim
      height: gk.middle
      contentWidth: width
      contentHeight: col.implicitHeight
      interactive: contentHeight > height + 1
      clip: interactive
      boundsBehavior: Flickable.StopAtBounds
      Behavior on contentY { enabled: !view.moving && gk.visible; NumberAnimation { duration: Tokens.base; easing.type: Tokens.move } }
      Column {
        id: col
        x: view.rim
        width: gk.width
        bottomPadding: view.rim

        // the game to continue
        Cap { k: gk; text: "CONTINUE"; visible: !!gk.cont; topPadding: gk.u(16) }
        Item {
            id: contCard
            Accessible.role: Accessible.Button
            Accessible.name: gk.cont ? (gk.cont.running ? "Show " : "Play ") + gk.cont.name : ""
            Accessible.description: gk.cont ? gk.stateOf(gk.cont) : ""
            Accessible.onPressAction: gk.play(gk.cont)
            visible: !!gk.cont
            width: parent.width
            height: visible ? gk.u(200) : 0
            Ring { k: gk; on: gk.sel === 0 && !!gk.cont && !gk.atSwitch; r: gk.u(22) }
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
                anchors { left: parent.left; leftMargin: gk.u(22); right: parent.right; rightMargin: gk.u(22); bottom: playPill.top; bottomMargin: gk.u(12) }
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
                    text: gk.cont ? [gk.cont.when, gk.cont.last, gk.cont.tag === "own cache" ? "its own shader cache" : gk.cont.tag].filter(x => x).join(" · ") : ""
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
                        onPositionChanged: m => gk.point(0, false, this, m); onClicked: gk.play(gk.cont) }
            Rectangle {         // its switch, over the picture
                anchors { right: playPill.left; rightMargin: gk.u(10); verticalCenter: playPill.verticalCenter }
                visible: !!gk.cont && gk.cont.can !== false
                width: contTune.implicitWidth + 2 * gk.u(14); height: playPill.height; radius: height / 2
                Accessible.role: Accessible.CheckBox
                Accessible.name: gk.cont ? "Let Game Keeper tune " + gk.cont.name : ""
                Accessible.checked: !!gk.cont && gk.tuned(gk.cont)
                Accessible.onPressAction: gk.flip(gk.cont)
                Accessible.onToggleAction: gk.flip(gk.cont)
                color: Qt.rgba(0, 0, 0, 0.45)
                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.22)
                Ring { k: gk; on: gk.sel === 0 && gk.atSwitch; r: height / 2 }
                Row {
                    id: contTune
                    anchors.centerIn: parent
                    spacing: gk.u(10)
                    Text { anchors.verticalCenter: parent.verticalCenter; color: "white"; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: gk.u(13)
                           text: gk.cont ? (gk.said[gk.cont.appid] || (gk.cont.soon ? gk.cont.state : "Tuned")) : "" }
                    Toggle { anchors.verticalCenter: parent.verticalCenter; pal: gk.pal; ui: gk.ui; on: !!gk.cont && gk.tuned(gk.cont) }
                }
                MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onPositionChanged: m => gk.point(0, true, this, m); onClicked: gk.flip(gk.cont) }
            }
        }

        // the others played lately
        Item {
            visible: gk.rest.length > 0
            width: parent.width; height: visible ? gamesCap.height : 0
            Cap { id: gamesCap; k: gk; text: "YOUR GAMES" }
            Text { anchors { right: parent.right; rightMargin: gk.u(12); baseline: gamesCap.baseline } text: "Let Game Keeper tune it"; color: gk.pal.fgDim; font.family: Tokens.font.ui; font.pixelSize: gk.u(12.5) }
        }
        Repeater {
            id: gameRows
            model: gk.rest
            delegate: Item {
                id: grow
                required property var modelData
                required property int index
                readonly property int at: gk.firstGame + index
                Accessible.role: Accessible.Button
                Accessible.name: (modelData.running ? "Show " : "Play ") + modelData.name
                Accessible.description: [modelData.when, gk.stateOf(modelData)].filter(x => x).join(", ")
                Accessible.onPressAction: gk.play(modelData)
                width: col.width
                height: gk.u(70)
                Rectangle { anchors.fill: parent; radius: gk.u(18); color: gk.sel === grow.at ? gk.atSwitch ? gk.ink : gk.ink2 : "transparent"
                            Behavior on color { ColorAnimation { duration: Tokens.ms(170) } } }
                Ring { k: gk; on: gk.sel === grow.at && !gk.atSwitch }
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
                    anchors { left: thumb.right; leftMargin: gk.u(16); right: sw.left; rightMargin: gk.u(10); verticalCenter: parent.verticalCenter }
                    spacing: gk.u(4)
                    Text { width: parent.width; text: grow.modelData.name; color: gk.pal.fg; elide: Text.ElideRight
                           font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gk.u(15.5) }
                    Text { width: parent.width; text: [grow.modelData.when, gk.stateOf(grow.modelData), grow.modelData.tag].filter(x => x).join(" · ")
                           color: gk.pal.fgDim; elide: Text.ElideRight; font.family: Tokens.font.ui; font.pixelSize: gk.u(13) }
                }
                MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onPositionChanged: m => gk.point(grow.at, false, this, m); onClicked: gk.play(grow.modelData) }
                Item {
                    id: sw
                    anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                    width: gk.u(38) + 2 * gk.u(12)
                    enabled: grow.modelData.can !== false
                    opacity: enabled ? 1 : 0.4
                    Ring { k: gk; on: gk.sel === grow.at && gk.atSwitch; anchors.fill: swt; anchors.margins: -gk.u(5); r: swt.radius + gk.u(2.5) }
                    Toggle { id: swt; anchors.centerIn: parent; pal: gk.pal; ui: gk.ui; on: gk.tuned(grow.modelData) }
                    Accessible.role: Accessible.CheckBox
                    Accessible.name: "Let Game Keeper tune " + grow.modelData.name
                    Accessible.checked: swt.on
                    Accessible.onPressAction: gk.flip(grow.modelData)
                    Accessible.onToggleAction: gk.flip(grow.modelData)
                    MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                onPositionChanged: m => gk.point(grow.at, true, this, m); onClicked: gk.flip(grow.modelData) }
                }
            }
        }

        // what Game Keeper said
        Cap { k: gk; text: "NOTICES"; visible: gk.notes.length > 0 }
        Repeater {
            id: noteRows
            model: gk.notes
            delegate: Item {
                id: nrow
                required property var modelData
                required property int index
                readonly property int at: gk.firstNote + index
                readonly property bool offers: !!(modelData.action && modelData.action.do) && !(modelData.action.do === "tune" && gk.asked[modelData.appid] !== undefined)
                readonly property string outcome: (modelData.action && modelData.action.do === "rollback" && gk.said.undo) || (modelData.action && modelData.action.do === "tune" && gk.said[modelData.appid]) || modelData.done || ""
                width: col.width
                height: Math.max(nText.implicitHeight, nDo.visible ? nDo.height : 0) + 2 * gk.u(11)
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
                    anchors { left: nIcon.right; leftMargin: gk.u(14); right: nDo.visible ? nDo.left : parent.right; rightMargin: gk.u(14) }
                    y: gk.u(11)
                    spacing: gk.u(3)
                    Text { width: parent.width; text: nrow.modelData.title; color: gk.pal.fg; wrapMode: Text.Wrap
                           font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: gk.u(14.5) }
                    Text { width: parent.width; text: nrow.modelData.body; color: gk.pal.fgDim; wrapMode: Text.Wrap; maximumLineCount: 5
                           elide: Text.ElideRight; font.family: Tokens.font.ui; font.pixelSize: gk.u(13) }
                    Text { visible: text !== ""; width: parent.width; text: nrow.outcome; color: gk.pal.fg; wrapMode: Text.Wrap
                           font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: gk.u(13) }
                }
                MouseArea { anchors.fill: parent; hoverEnabled: true; onPositionChanged: m => gk.point(nrow.at, false, this, m) }
                Push {
                    id: nDo
                    anchors { right: parent.right; rightMargin: gk.u(12); verticalCenter: parent.verticalCenter }
                    visible: nrow.offers
                    pal: gk.pal; ui: gk.ui
                    strong: gk.sel === nrow.at
                    text: nrow.modelData.action ? nrow.modelData.action.label || "" : ""
                    onClicked: gk.act(nrow.modelData)
                }
            }
        }

      }
    }

    Column {
        id: foot
        y: gk.headH + gk.middle
        width: gk.width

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
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: "Controller: " + modelData[1]
                    Accessible.checked: chosen
                    Accessible.onPressAction: gk.setMode(modelData[2])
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
                                onPositionChanged: m => gk.point(mode.at, false, this, m); onClicked: gk.setMode(mode.modelData[2]) }
                }
            }
        }
        Text {
            id: hint
            width: parent.width - gk.u(8)
            x: gk.u(6)
            topPadding: gk.u(11)
            height: topPadding + 2 * lines.height       // (two lines, whatever it says: nothing moves as the words change)
            TextMetrics { id: lines; font: hint.font; text: "Ag" }
            text: gk.atSwitch ? "A tuned game starts with the settings its Proton build needs, at full power. While Steam is open the change waits: it's made as soon as Steam closes."
                : gk.modeNow === "auto" ? "In a game, hold Guide for the game menu: the pointer, your windows, closing a game that froze."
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
            Accessible.role: Accessible.Button
            Accessible.name: "Settings"
            Accessible.onPressAction: gk.openSettings()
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
                        onPositionChanged: m => gk.point(gk.settingsAt, false, this, m); onClicked: gk.openSettings() }
        }
    }
}
