import QtQuick
import QtQuick.Effects
import QtCore
import Atom
import Atom.Native
import Rice
import "../theme"       // the Theme page's parts: LensPage (the focus that walks a page), Focusable, StudioChip

// Atom Manager: the launcher's settings page (the gear at the bottom right; F1, a pad's View), the same in every
// launcher style, built like the Theme page: on the left who it is (the emblem, the version, whether it's up to
// date) and its sections, each with its value now; on the right the section, whole.
//   Updates   the version, the channel (stable, beta, alpha), whether a release waits (Check now: rice.py manager
//             check), Update (rice.py update start: a custom build asks first; the progress shows live from
//             update-progress.json), what's new (atom/updater.py is the engine)
//   Health    rice.py doctor's checks: what to fix (A copies the fix), then everything in place
//   Credits   the people (git history) and the projects it stands on (atom/data/credits.json: A opens one)
//   System    the machine as a bug report wants it, the features on here, copy it, report an issue
// Its data: `rice.py manager [check|doctor]` (atom/manager.py). One lens walks it all as on the Theme page: the keys
// and a pad's D-pad spatially, the pointer where it rests; A does, B goes back to the sections and then out (key()
// returns false), LB/RB (Tab) the section. Under Shell.debug what acts (opening a page, copying, updating) is logged.
LensPage {
    id: mp
    required property var launcher
    required property RicePalette rice
    required property string screenName
    logName: "manager"
    inputMode: Gamepad.inUse ? "pad" : "keys"
    readonly property string actKey: inputMode === "pad" ? "A" : inputMode === "keys" ? "Enter" : ""
    property real veil: 0.5
    property string wideFamily: wideFont.status === FontLoader.Ready ? wideFont.name : Tokens.font.display
    signal leave()                          // up past the top: the host's top bar
    onPast: (dx, dy) => { if (dy < 0) leave() }
    signal giveKeys()
    FontLoader { id: wideFont; source: Qt.resolvedUrl("../../fonts/HubotSans.ttf") }
    readonly property real mainX: sideCol.x + sideCol.width * sideCol.scale + sideGap
    readonly property real mainWidth: Math.max(320, width - mainX - sideMargin)

    // ---------------------------------------------------------------- the data (rice.py manager)
    property var info: null
    property var health: null
    property string busy: ""                // "" | "info" | "check" | "doctor"
    property string checkError: ""
    readonly property var repo: info ? info.repo : ({})
    readonly property var upd: info ? info.update : ({})
    readonly property var sys: info ? info.system : ({})
    readonly property bool available: !!upd.available
    readonly property bool critical: !!upd.critical
    readonly property bool developer: upd.mode === "developer"
    readonly property var blockers: upd.blockers || []
    readonly property var custom: upd.custom || []
    readonly property string channel: upd.channel || "alpha"
    // channels that get releases now (rice.py update check writes them; older state files: all of them)
    readonly property var openChannels: upd.open || ["stable", "beta", "alpha"]
    function isOpen(c) { return mp.openChannels.indexOf(c) >= 0 }
    // nothing at all on the channel (a closed one): say so instead of "up to date"
    readonly property bool emptyChannel: !!upd.checked && !upd.latest && !mp.developer
    // a running update (its own unit writes this as it goes; it outlives the launcher)
    readonly property string home: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "")
    WatchedJson { id: progW; path: mp.home + "/.local/state/rice/update-progress.json" }
    readonly property var prog: progW.value || ({})
    readonly property bool updating: prog.state === "running" && Date.now() / 1000 - (prog.started || 0) < 3 * 3600
    readonly property bool lastFailed: (prog.state === "failed" || prog.state === "rolledback") && Date.now() / 1000 - (prog.finished || 0) < 86400
    property bool confirming: false         // the custom build's warning is up
    property bool goingBack: false          // "Go back to ..." asks once more
    readonly property bool asking: confirming || goingBack
    readonly property var undo: upd.undo && upd.undo.version ? upd.undo : null      // the version before the last update, while it can be had
    onUpdatingChanged: if (!updating) load()
    readonly property string version: repo.version || ""
    function load() { busy = "info"; sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" manager #minfo') }
    function check() {
        if (busy === "check") return
        busy = "check"
        say("Asking for news…")
        sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" manager check #mcheck')
    }
    function runDoctor() {
        if (busy === "doctor") return
        busy = "doctor"
        sh.connectSource('python3 "$HOME/.config/plasma-rice/rice.py" manager doctor #mdoctor')
    }
    RiceShell {
        id: sh
        onNewData: (source, data) => {
            const kind = (source.match(/#(\w+)(?: \d+)?$/) || [])[1], out = data["stdout"] ?? ""
            disconnectSource(source)
            if (kind === "copy" || kind === "open") return
            if (kind === "mstart" || kind === "mback") {
                let r = null
                try { r = JSON.parse(out) } catch (e) { r = null }
                mp.say(r && r.started ? (kind === "mback" ? "Going back" : "Updating") + ": your desktop restarts at the end"
                                      : (r && r.message) || (kind === "mback" ? "It didn't start" : "The update didn't start"))
                return
            }
            if (kind === "mchan") { mp.busy = ""; mp.load(); return }
            if (mp.busy === kind.slice(1)) mp.busy = ""
            let v = null
            try { v = JSON.parse(out) } catch (e) { v = null }
            if (!v) { if (kind !== "minfo") mp.say("That didn't work"); return }
            if (kind === "mdoctor") { mp.health = v; mp.relensSoon(); return }
            const first = !mp.info
            mp.info = v
            mp.checkError = (v.update && v.update.error) || ""
            if (first && (!mp.focused || !mp.focused.inSide)) { mp.lastKey = ({}); mp.enterSoon() }
            if (kind === "mcheck") {
                mp.checkError = v.update.error || ""
                mp.say(mp.checkError ? "Couldn't reach GitHub" : v.update.available ? "Atom Desktop " + v.update.latest + " is out"
                       : v.update.mode === "developer" ? "Checked: your developer copy stays as it is" : "You're up to date")
            }
            mp.relensSoon()
            if (!mp.focused) mp.refocusSoon()
        }
    }
    function ago(t) {
        if (!t) return "never"
        const s = Math.max(0, Date.now() / 1000 - t)
        if (s < 60) return "just now"
        if (s < 3600) return Math.round(s / 60) + " min ago"
        if (s < 86400) return Math.round(s / 3600) + " h ago"
        const dd = Math.round(s / 86400)
        return dd === 1 ? "yesterday" : dd + " days ago"
    }
    readonly property var status: {
        if (!info) return { icon: "progress_activity", text: "Looking…", tone: "dim" }
        if (updating) return { icon: "progress_activity", text: (prog.undo ? "Going back to " : "Updating to ") + (prog.target || "…"), tone: "accent" }
        if (busy === "check") return { icon: "progress_activity", text: "Checking…", tone: "dim" }
        if (developer) return { icon: "code", text: "Developer copy", tone: "dim" }
        if (blockers.length) return { icon: "block", text: "Not supported here", tone: "bad" }
        if (critical) return { icon: "gpp_maybe", text: "Critical update", tone: "bad" }
        if (available) return { icon: "system_update", text: upd.latest + " is out", tone: "accent" }
        if (!upd.checked) return { icon: "help", text: "Not checked yet", tone: "dim" }
        if (emptyChannel) return { icon: "hourglass_empty", text: "Nothing on " + channel + " yet", tone: "dim" }
        return { icon: "check_circle", text: "Up to date", tone: "ok" }
    }
    function toneColor(t) { return t === "bad" ? look.bad : t === "ok" ? look.ok : t === "accent" ? look.primary : look.fgDim }

    // ---------------------------------------------------------------- what it does (dry runs under Shell.debug)
    function openUrl(u, what) {
        if (!u) return
        if (Shell.debug) { console.warn("ATOM manager run open", u); return }
        say("Opening " + (what || "it") + "…")
        Qt.openUrlExternally(u)
        launcher.close()
    }
    function copy(text, what) {
        if (Shell.debug) { console.warn("ATOM manager run copy", what); say(what + " copied"); return }
        sh.exec("copy", ["wl-copy", "--", text])
        say(what + " copied")
    }
    // Update (or a developer copy's Switch to releases): a custom build asks first (confirming), then the update
    // runs in its own unit: rice.py update start [--force]
    function update() {
        if ((custom.length || developer) && !confirming) {
            confirming = true
            Qt.callLater(() => mp.focusKey("up:cancel", "key"))
            return
        }
        const force = confirming
        confirming = false
        if (Shell.debug) { console.warn("ATOM manager run update", force ? "--force" : ""); say("Updating (dry run)"); return }
        say("Starting the update…")
        sh.exec("mstart", ["python3", sh.home + "/.config/plasma-rice/rice.py", "update", "start"].concat(force ? ["--force"] : []))
    }
    function cancelUpdate() { confirming = false; goingBack = false; Qt.callLater(() => mp.focusKey(mp.entryKey(), "key")) }
    // Back to the version before the last update: asks once, then rice.py update rollback, in the updater's unit too
    function goBack() {
        if (!goingBack) {
            goingBack = true
            Qt.callLater(() => mp.focusKey("up:cancel", "key"))
            return
        }
        goingBack = false
        if (Shell.debug) { console.warn("ATOM manager run rollback"); say("Going back (dry run)"); return }
        say("Going back…")
        sh.exec("mback", ["python3", sh.home + "/.config/plasma-rice/rice.py", "update", "rollback", "--background"])
    }
    function day(t) { return Region.date(new Date(t * 1000), "d MMMM") }
    function setChannel(c) {
        if (c === channel) return
        if (Shell.debug) { console.warn("ATOM manager run channel", c); return }
        busy = "chan"
        sh.exec("mchan", ["python3", sh.home + "/.config/plasma-rice/rice.py", "update", "channel", c])
    }
    readonly property var channels: [
        { id: "stable", name: "Stable", icon: "verified", what: "Finished releases and their fixes. The calm choice." },
        { id: "beta", name: "Beta", icon: "science", what: "The next features a little early, nearly ready." },
        { id: "alpha", name: "Alpha", icon: "bolt", what: "The newest work as it lands. Things may break." },
    ]
    function bugReport() {
        const s = sys, r = repo
        const lines = ["Atom Desktop " + version + (r.commit ? " (" + r.commit + (r.dirty ? ", local changes" : "") + (upd.mode === "developer" ? ", developer copy" : "") + ")" : ""),
                       "OS: " + s.os, "Plasma: " + s.plasma + (s.supported ? "" : " (not the supported " + s.supportedPlasma + ")"),
                       "Frameworks: " + s.frameworks, "Qt: " + s.qt, "Kernel: " + s.kernel, "Session: " + s.session]
            .concat((s.gpus || []).map((g, i) => "GPU " + (i + 1) + ": " + g))
            .concat(["Features on: " + ((info && info.features) || []).filter(f => f.on).map(f => f.id).join(", ")])
        if (health) lines.push("Health: " + (health.bad ? health.checks.filter(c => !c.ok).map(c => "FIX " + c.what).join("; ") : "all " + health.checks.length + " checks pass"))
        return lines.join("\n")
    }

    // ---------------------------------------------------------------- the sections
    readonly property var sections: [
        { id: "updates", icon: "system_update", name: "Updates" },
        { id: "health", icon: "health_and_safety", name: "Health" },
        { id: "credits", icon: "favorite", name: "Credits" },
        { id: "system", icon: "computer", name: "This machine" },
    ]
    section: "updates"
    function summary(id) {
        if (!info) return "…"
        if (id === "updates") return status.text + " · " + channel + " · checked " + ago(upd.checked)
        if (id === "health") return !health ? (busy === "doctor" ? "Checking…" : "Not run yet") : health.bad ? health.bad + (health.bad === 1 ? " thing" : " things") + " to fix" : "All " + health.checks.length + " checks pass"
        if (id === "credits") { const n = (info.credits || []).reduce((a, g) => a + g.items.length, 0); return (info.contributors || []).length + " people · " + n + " projects" }
        if (id === "system") return [sys.os, "Plasma " + sys.plasma].filter(Boolean).join(" · ")
        return ""
    }
    function setSection(id, enter) {
        if (id !== "updates") { confirming = false; goingBack = false }
        if (id !== section) {
            section = id
            if (Shell.debug) console.warn("ATOM manager section", id)
            if (id === "health" && !health && busy !== "doctor") runDoctor()
        }
        if (enter) enterSoon()
        relensSoon()
    }
    function openSection(id) { setSection(id || "updates", true) }
    onRailed: (id, enter) => setSection(id, enter)
    function stepSection(dir) {
        const i = sections.findIndex(s => s.id === section), n = sections[(i + dir + sections.length) % sections.length]
        const inSide = !!(focused && focused.inSide)
        setSection(n.id, !inSide)
        if (inSide) focusKey("sec:" + n.id, "key")
    }
    firstKey: function () {
        return section !== "updates" ? "" : asking ? "up:cancel" : developer ? "up:switch" : available && !blockers.length ? "up:update" : "up:check"
    }
    body: sectionBody
    sideScale: sideCol.scale
    function wheel(dy) { sectionBody.wheel(dy) }
    readonly property var head: {
        if (section === "updates") return { title: "Updates", sub: "Atom Desktop" + (version ? " " + version : "") + " · the " + channel + " channel" + (repo.url ? " · from " + repo.url.replace(/^https:\/\//, "") : "") }
        if (section === "health") return { title: "Health", sub: "Is every piece in place? The same checks as atom doctor in a terminal" + (health ? " · run " + ago(health.now) : "") }
        if (section === "credits") return { title: "Credits", sub: "The people who made it and the projects it stands on" }
        return { title: "This machine", sub: "What a bug report needs · made for Plasma " + (sys.supportedPlasma || "") + " on Wayland" }
    }

    // ---------------------------------------------------------------- the keys (the host forwards them)
    function key(event) {
        const k = event.key
        if (k === Qt.Key_Left) move(-1, 0)
        else if (k === Qt.Key_Right) move(1, 0)
        else if (k === Qt.Key_Up) move(0, -1)
        else if (k === Qt.Key_Down) move(0, 1)
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) activate()
        else if (k === Qt.Key_Escape) {
            if (asking) cancelUpdate()
            else if (focused && !focused.inSide) focusKey("sec:" + section, "key")
            else return false
        }
        else if (k === Qt.Key_Tab) stepSection(1)
        else if (k === Qt.Key_Backtab) stepSection(-1)
        else return false
        return true
    }

    // ================================================================ the page
    Rectangle { anchors.fill: parent; color: C.alpha(mp.look.surfaceLowest, mp.look.light ? Math.max(mp.veil, 0.62) : mp.veil) }
    LensLayer { page: mp; part: "glow" }

    // ---------------------------------------------------------------- left: who it is, then the sections
    Column {
        id: sideCol
        x: mp.sideMargin
        y: mp.effTopInset + mp.cd(10)
        width: mp.d(460)
        spacing: mp.d(18)
        transformOrigin: Item.TopLeft
        readonly property real availH: Math.max(200, mp.height - (mp.maxTopInset + 10 * mp.maxChromeScale) - mp.maxFooterReserve - 12 * mp.maxChromeScale)
        scale: Math.min(1, availH / Math.max(1, implicitHeight), (mp.width * 0.285) / Math.max(1, width))
        Item {          // the identity panel: accent glass, as the Theme page's screen panel
            id: ident
            x: -mp.d(16)
            width: parent.width + mp.d(32)
            height: identCol.height + mp.d(44)
            RectangularShadow { anchors.fill: parent; radius: mp.d(26); blur: mp.d(40); offset.y: mp.d(16); spread: -mp.d(6); color: Qt.rgba(0, 0, 0, 0.22) }
            Rectangle {
                anchors.fill: parent
                radius: mp.d(26)
                color: C.alpha(C.mix(mp.look.surfaceLowest, mp.look.primary, 0.16), 0.66)
                border.width: mp.d(1.5)
                border.color: C.alpha(mp.critical ? mp.look.bad : mp.look.primary, 0.45)
            }
            Column {
                id: identCol
                x: mp.d(34); y: mp.d(22)
                width: parent.width - 2 * mp.d(34)
                spacing: mp.d(18)
                Row {
                    spacing: mp.d(18)
                    Rectangle {         // the jewel
                        width: mp.d(68); height: width; radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: mp.look.primary } GradientStop { position: 1; color: mp.look.tertiary } }
                        Emblem { anchors.centerIn: parent; scale: parent.width * 0.62 / 34
                                 c1: "#ffffff"; c2: C.mix(mp.look.tertiary, "#ffffff", 0.55); c3: C.mix(mp.look.red, "#ffffff", 0.15); c4: C.mix(mp.look.teal, "#ffffff", 0.15); glow: "#ffffff" }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: mp.d(4)
                        Text { text: "ATOM MANAGER"; color: mp.look.primary; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(13); font.letterSpacing: mp.d(1.4) }
                        Text { text: "Atom Desktop"; color: mp.look.fg; font.family: mp.wideFamily; font.variableAxes: mp.wideAxes(118, 650); font.weight: Font.DemiBold; font.pixelSize: mp.d(32) }
                        Text { text: mp.version ? "Version " + mp.version + (mp.repo.commit ? " · " + mp.repo.commit : "") : " "; color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(15) }
                    }
                }
                Rectangle {     // where it stands
                    height: mp.d(40); width: stRow.width + mp.d(30); radius: height / 2
                    color: C.alpha(mp.toneColor(mp.status.tone), mp.status.tone === "dim" ? 0.10 : 0.18)
                    Behavior on color { ColorAnimation { duration: Tokens.ms(300) } }
                    Row {
                        id: stRow
                        anchors.centerIn: parent
                        spacing: mp.d(8)
                        Glyph { anchors.verticalCenter: parent.verticalCenter; icon: mp.status.icon; size: mp.d(21)
                                color: mp.status.tone === "dim" ? mp.look.fgDim : mp.toneColor(mp.status.tone) }
                        Text { anchors.verticalCenter: parent.verticalCenter; text: mp.status.text; color: mp.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(15.5) }
                    }
                }
            }
        }
        Column {
            width: parent.width
            spacing: mp.d(4)
            Repeater {
                model: mp.sections
                Rail { required property var modelData; studio: mp; sec: modelData }
            }
        }
    }

    // ---------------------------------------------------------------- right: the section
    Item {
        id: mainCol
        x: mp.mainX
        y: mp.effTopInset
        width: mp.mainWidth
        height: mp.height - y - mp.footerReserve
        Item {
            id: header
            width: parent.width
            height: Math.min(mp.d(96), mp.height * 0.115)
            readonly property real hs: height / 96
            Column {
                anchors.bottom: parent.bottom
                spacing: header.hs * 12
                Text { text: mp.head.title; color: mp.look.fg; font.family: mp.wideFamily; font.variableAxes: mp.wideAxes(118, 650); font.pixelSize: header.hs * 50 }
                Text { width: header.width; elide: Text.ElideRight; text: mp.head.sub; color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: header.hs * 17 }
            }
        }
        LensBody {
            id: sectionBody
            page: mp
            y: header.height + mp.cd(24)
            x: -pad
            height: parent.height - y
            contentRoom: parent.width
            sourceComponent: mp.section === "updates" ? updatesC : mp.section === "health" ? healthC : mp.section === "credits" ? creditsC : systemC
            NumberAnimation on opacity { id: bodyIn; from: 0; to: 1; duration: Tokens.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tokens.calmIn }
        }
    }
    onSectionChanged: bodyIn.restart()

    // ---------------------------------------------------------------- the parts
    // a section in the side column (as the Theme page's): its icon, its name, its value now
    component Rail: Focusable {
        id: ri
        required property var sec
        readonly property bool open: studio.section === sec.id
        width: studio.d(460); height: studio.d(74)
        rail: true; inSide: true
        fkey: "sec:" + sec.id
        lensRadius: studio.d(18)
        desc: "<b>" + sec.name + "</b> " + studio.summary(sec.id)
        act: "Open"
        Accessible.role: Accessible.PageTab
        Accessible.selected: open
        Rectangle {
            anchors.fill: parent; radius: ri.studio.d(18)
            color: ri.open ? C.alpha(ri.studio.look.fg, 0.11) : ri.hovered ? C.alpha(ri.studio.look.fg, 0.06) : "transparent"
            Behavior on color { ColorAnimation { duration: Tokens.ms(300) } }
        }
        Text { x: ri.studio.d(18); width: ri.studio.d(36); anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignHCenter
               text: ri.sec.icon; color: ri.open ? ri.studio.look.primary : ri.studio.look.fgDim; font.family: Tokens.font.icons; font.pixelSize: ri.studio.d(27) }
        Column {
            x: ri.studio.d(72); anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - ri.studio.d(14)
            spacing: ri.studio.d(6)
            Text { text: ri.sec.name; color: ri.studio.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: ri.studio.d(19) }
            Text { width: parent.width; text: ri.studio.summary(ri.sec.id); elide: Text.ElideRight; color: ri.studio.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: ri.studio.d(14.5) }
        }
    }
    // a glass card the lens can rest on (its children are its content: they sit inside its padding)
    component Card: Focusable {
        id: cd
        property real pad: studio.d(22)
        property color tint: "transparent"
        default property alias content: inner.data
        height: inner.childrenRect.height + 2 * pad
        lensRadius: studio.d(20)
        Rectangle {
            anchors.fill: parent; radius: cd.studio.d(20)
            color: cd.tint.a > 0 ? cd.tint : C.alpha(cd.studio.look.surfaceHigh, cd.hovered ? 0.62 : 0.44)
            Behavior on color { ColorAnimation { duration: Tokens.ms(220) } }
        }
        Item { id: inner; x: cd.pad; y: cd.pad; width: cd.width - 2 * cd.pad; height: childrenRect.height }
    }
    // an icon that spins while it's "progress_activity" (a separate glyph: a stopped animator leaves its angle)
    component Glyph: Item {
        id: gl
        property string icon: ""
        property color color: "white"
        property real size: 20
        implicitWidth: size; implicitHeight: size
        Text { anchors.centerIn: parent; visible: gl.icon !== "progress_activity"; text: gl.icon; color: gl.color; font.family: Tokens.font.icons; font.pixelSize: gl.size }
        Text {
            anchors.centerIn: parent; visible: gl.icon === "progress_activity"; text: "progress_activity"; color: gl.color; font.family: Tokens.font.icons; font.pixelSize: gl.size
            RotationAnimator on rotation { running: gl.icon === "progress_activity" && gl.visible; from: 0; to: 360; duration: 1100; loops: Animation.Infinite }
        }
    }
    component Heading: Text {
        property Item studio
        color: studio.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: studio.d(13); font.letterSpacing: studio.d(1.3)
        topPadding: studio.d(14)
    }

    // ---- Updates
    Component {
        id: updatesC
        Column {
            width: mainCol.width
            spacing: mp.d(18)
            Item {          // where it stands, and what to do about it
                id: upCard
                width: Math.min(parent.width, mp.d(940))
                height: upRow.height + mp.d(56)
                readonly property string tone: mp.status.tone
                Rectangle {
                    anchors.fill: parent; radius: mp.d(26)
                    color: C.alpha(C.mix(mp.look.surfaceLowest, mp.toneColor(upCard.tone), upCard.tone === "dim" ? 0.05 : 0.14), 0.7)
                    border.width: mp.d(1.5); border.color: C.alpha(mp.toneColor(upCard.tone), upCard.tone === "dim" ? 0.18 : 0.42)
                    Behavior on color { ColorAnimation { duration: Tokens.ms(400) } }
                }
                Row {
                    id: upRow
                    x: mp.d(30); y: mp.d(28)
                    spacing: mp.d(26)
                    Rectangle {
                        width: mp.d(84); height: width; radius: width / 2
                        color: C.alpha(mp.toneColor(upCard.tone), 0.18)
                        Glyph { anchors.centerIn: parent; icon: mp.status.icon; size: mp.d(44); color: upCard.tone === "dim" ? mp.look.fg : mp.toneColor(upCard.tone) }
                    }
                    Column {
                        id: upText
                        spacing: mp.d(10)
                        width: upCard.width - mp.d(84) - mp.d(26) - 2 * mp.d(30)
                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            text: !mp.info ? "Looking…" : mp.updating ? (mp.prog.undo ? "Going back to " : "Updating to ") + mp.prog.target + "…" : mp.busy === "check" ? "Asking GitHub for news…"
                                : mp.developer ? "Developer copy" : mp.blockers.length ? "This system isn't supported"
                                : mp.critical ? "A critical update is waiting" : mp.available ? "Atom Desktop " + mp.upd.latest + " is out"
                                : mp.emptyChannel ? "Nothing on the " + mp.channel + " channel yet" : "You're up to date"
                            color: mp.look.fg; font.family: mp.wideFamily; font.variableAxes: mp.wideAxes(112, 600); font.pixelSize: mp.d(30)
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            visible: text !== ""
                            text: !mp.info ? ""
                                : mp.updating ? (mp.prog.message || "")
                                : mp.developer ? "You're working on " + (mp.upd.branch || "a branch") + ": the updater leaves your copy alone."
                                  + (mp.upd.latest ? " The newest " + mp.channel + " release is " + mp.upd.latest + "." : "")
                                : mp.blockers.length ? mp.blockers.join(". ") + "."
                                : mp.critical ? (mp.upd.summary || "It fixes a security problem: update as soon as you can.")
                                : mp.available ? (mp.upd.summary || "A new " + mp.channel + " release is ready.")
                                : mp.emptyChannel ? (mp.isOpen(mp.channel) ? "No release has come out on it so far."
                                                     : "Atom is alpha-only for now: every release lands on Alpha. Switch to it below to keep getting updates.")
                                : "Atom Desktop " + mp.version + " is the newest on the " + mp.channel + " channel."
                            color: mp.look.fg; opacity: 0.86; font.family: Tokens.font.ui; font.pixelSize: mp.d(16.5)
                        }
                        Text {      // what else the update does
                            width: parent.width; wrapMode: Text.WordWrap
                            readonly property var inst: mp.upd.install || ({})
                            readonly property var all: (inst.repo || []).concat((inst.aur || []).map(x => x + " (AUR)"))
                            visible: mp.available && !mp.updating && !mp.blockers.length && all.length > 0
                            text: "It also installs " + all.join(", ") + "."
                            color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14.5)
                        }
                        Text {      // what to know: a release that was refused and why, what this system can't do by itself
                            width: parent.width; wrapMode: Text.WordWrap
                            visible: !mp.updating && !mp.blockers.length && text !== ""
                            text: (mp.upd.warnings || []).map(w => w.charAt(0).toUpperCase() + w.slice(1)).join(". ")
                            color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14.5)
                        }
                        Text {
                            width: parent.width; wrapMode: Text.WordWrap
                            visible: mp.lastFailed && !mp.updating
                            text: (mp.prog.undo ? "Going back didn't work: " : mp.prog.state === "rolledback" ? "The last update was undone: " : "The last update didn't finish: ") + (mp.prog.message || "") + " (details in " + String(mp.prog.log || "").replace(mp.home, "~") + ")"
                            color: mp.look.bad; font.family: Tokens.font.ui; font.pixelSize: mp.d(14.5)
                        }
                        Text {
                            visible: !!mp.info && !mp.updating
                            text: ["Checked " + mp.ago(mp.upd.checked), mp.repo.commit ? "commit " + mp.repo.commit : "", mp.developer && mp.upd.devBehind ? "main has " + mp.upd.devBehind + " new commits" : "",
                                   mp.checkError ? "couldn't reach GitHub" : ""].filter(Boolean).join(" · ")
                            color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14.5)
                        }
                        Text {
                            visible: !!mp.undo && !mp.updating && !mp.asking
                            width: parent.width; wrapMode: Text.WordWrap
                            text: mp.undo ? "Updated from " + mp.undo.version + " on " + mp.day(mp.undo.at) + ". You can go back to it until " + mp.day(mp.undo.until) + "." : ""
                            color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14.5)
                        }
                        Column {    // the update's steps as it goes: a slim bar of segments, then where it is
                            visible: mp.updating
                            width: parent.width
                            spacing: mp.d(10)
                            topPadding: mp.d(4)
                            readonly property var steps: mp.prog.steps || []
                            readonly property int at: Math.max(0, steps.indexOf(mp.prog.step))
                            Row {
                                spacing: mp.d(6)
                                Repeater {
                                    model: parent.parent.steps
                                    Rectangle {
                                        required property string modelData
                                        required property int index
                                        readonly property bool done: (mp.prog.done || []).indexOf(modelData) >= 0
                                        readonly property bool now: mp.prog.step === modelData
                                        width: (upText.width - mp.d(6) * (parent.parent.steps.length - 1)) / Math.max(1, parent.parent.steps.length)
                                        height: mp.d(6); radius: height / 2
                                        color: done ? mp.look.primary : now ? C.alpha(mp.look.primary, 0.55) : C.alpha(mp.look.fg, 0.14)
                                        Behavior on color { ColorAnimation { duration: Tokens.ms(400) } }
                                        SequentialAnimation on opacity {     // the step under way breathes, slowly
                                            running: now && mp.updating; loops: Animation.Infinite
                                            NumberAnimation { to: 0.45; duration: 900; easing.type: Easing.InOutSine }
                                            NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                                        }
                                        onNowChanged: if (!now) opacity = 1
                                    }
                                }
                            }
                            Text {
                                readonly property string name: mp.prog.step || ""
                                text: "Step " + (parent.at + 1) + " of " + parent.steps.length + " · " + name.charAt(0).toUpperCase() + name.slice(1)
                                color: mp.look.fgDim; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: mp.d(14.5)
                            }
                        }
                        Row {       // what to do
                            visible: !mp.updating && !mp.asking
                            topPadding: mp.d(8)
                            spacing: mp.d(12)
                            StudioChip {
                                studio: mp
                                fkey: "up:update"
                                visible: mp.available && !mp.blockers.length && !mp.asking
                                chosen: true
                                icon: "download"
                                text: mp.critical ? "Update now" : "Update to " + mp.upd.latest
                                act: "Update"
                                desc: "<b>Update</b> Atom Desktop " + mp.upd.latest + ": your build is kept as a backup first, the desktop restarts at the end, and it goes back by itself if anything breaks."
                                onActivated: mp.update()
                            }
                            StudioChip {
                                studio: mp
                                fkey: "up:switch"
                                visible: mp.developer && !!mp.upd.latestTag && !mp.blockers.length && !mp.asking
                                icon: "swap_horiz"
                                text: "Switch to releases"
                                act: "Switch"
                                desc: "<b>Switch to releases</b> Make this copy follow the " + mp.channel + " releases (" + mp.upd.latest + "). Your work is kept as a backup branch."
                                onActivated: mp.update()
                            }
                            StudioChip {
                                studio: mp
                                fkey: "up:check"
                                visible: !mp.asking
                                icon: "refresh"
                                text: mp.busy === "check" ? "Checking…" : "Check now"
                                act: "Check"
                                desc: "<b>Check now</b> Ask GitHub for releases on the " + mp.channel + " channel. Nothing changes on your desktop."
                                onActivated: mp.check()
                            }
                            StudioChip {
                                studio: mp
                                fkey: "up:back"
                                visible: !!mp.undo && !mp.asking
                                icon: "undo"
                                text: "Go back…"
                                act: "Go back"
                                desc: mp.undo ? "<b>Go back</b> To Atom Desktop " + mp.undo.version + ", with the settings and the desktop you had then. It asks first." : ""
                                onActivated: mp.goBack()
                            }
                        }
                        Rectangle {     // "Go back" asks once: what returns, what's kept
                            visible: mp.goingBack && !mp.updating
                            width: parent.width
                            height: backCol.height + mp.d(36)
                            radius: mp.d(18)
                            color: C.alpha(mp.look.fg, 0.06)
                            border.width: mp.d(1.5); border.color: C.alpha(mp.look.fg, 0.2)
                            Column {
                                id: backCol
                                x: mp.d(20); y: mp.d(18)
                                width: parent.width - 2 * mp.d(20)
                                spacing: mp.d(12)
                                Text { width: parent.width; wrapMode: Text.WordWrap
                                       text: mp.undo ? "Go back to " + mp.undo.version + "?" : ""
                                       color: mp.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(17) }
                                Text { width: parent.width; wrapMode: Text.WordWrap
                                       text: mp.undo ? "Atom, its settings and your desktop's layout return to how they were on " + mp.day(mp.undo.at)
                                                       + ", just before the update. What they are now is kept aside. Your apps stay open; the desktop restarts at the end." : ""
                                       color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14.5) }
                                Row {
                                    spacing: mp.d(12)
                                    StudioChip { studio: mp; fkey: "up:cancel"; visible: mp.goingBack; icon: "close"; text: "Cancel"; act: "Cancel"
                                                 desc: "<b>Cancel</b> Stay on " + mp.version + "."; onActivated: mp.cancelUpdate() }
                                    StudioChip { studio: mp; fkey: "up:goback"; visible: mp.goingBack; icon: "undo"; text: "Go back"; act: "Go back"
                                                 desc: "<b>Go back</b> To " + (mp.undo ? mp.undo.version : "") + ", now."; onActivated: mp.goBack() }
                                }
                            }
                        }
                        Rectangle {     // the custom build's warning (the user's words, 2026-11-23)
                            visible: mp.confirming
                            width: parent.width
                            height: warnCol.height + mp.d(36)
                            radius: mp.d(18)
                            color: C.alpha(mp.look.bad, 0.12)
                            border.width: mp.d(1.5); border.color: C.alpha(mp.look.bad, 0.5)
                            Column {
                                id: warnCol
                                x: mp.d(20); y: mp.d(18)
                                width: parent.width - 2 * mp.d(20)
                                spacing: mp.d(12)
                                Row {
                                    spacing: mp.d(10)
                                    Text { text: "warning"; color: mp.look.bad; font.family: Tokens.font.icons; font.pixelSize: mp.d(24) }
                                    Text { width: warnCol.width - mp.d(34); wrapMode: Text.WordWrap
                                           text: "Your Atom build seems custom, updating it will rewrite your personal code, proceed anyways?"
                                           color: mp.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(17) }
                                }
                                Text { width: parent.width; wrapMode: Text.WordWrap
                                       text: "Found: " + mp.custom.join(", ") + ". Your code is saved as a backup branch first (git branch --list 'backup/*'), so nothing is lost for good."
                                       color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14.5) }
                                Row {
                                    spacing: mp.d(12)
                                    StudioChip { studio: mp; fkey: "up:cancel"; visible: mp.confirming; icon: "close"; text: "Cancel"; act: "Cancel"
                                                 desc: "<b>Cancel</b> Keep your build as it is."; onActivated: mp.cancelUpdate() }
                                    StudioChip { studio: mp; fkey: "up:force"; visible: mp.confirming; icon: "download"; text: "Update anyway"; act: "Update"
                                                 desc: "<b>Update anyway</b> Back up your build, then replace it with " + mp.upd.latest + "."; onActivated: mp.update() }
                                }
                            }
                        }
                    }
                }
            }
            // the channel: which releases come
            Heading { studio: mp; text: "CHANNEL" }
            Row {
                spacing: mp.d(12)
                Repeater {
                    model: mp.channels
                    StudioChip {
                        required property var modelData
                        studio: mp
                        fkey: "chan:" + modelData.id
                        icon: modelData.icon
                        text: modelData.name
                        chosen: mp.channel === modelData.id
                        act: chosen ? Words.use(true) : "Switch to " + modelData.name
                        desc: "<b>" + modelData.name + "</b> " + modelData.what + (mp.isOpen(modelData.id) ? "" : " Empty for now: Atom is alpha-only.")
                        onActivated: mp.setChannel(modelData.id)
                    }
                }
            }
            Text {
                width: Math.min(parent.width, mp.d(940)); wrapMode: Text.WordWrap
                text: (mp.channels.find(c => c.id === mp.channel) || mp.channels[0]).what + " A channel takes its own releases and every steadier one."
                      + (mp.openChannels.length < mp.channels.length ? " For now Atom is alpha-only: it changes daily, so Beta and Stable stay empty until it's polished." : "")
                color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14.5)
            }
            // what's new: CHANGELOG.md (the waiting release's), a card per part, A opens it whole
            Heading { studio: mp; text: mp.upd.newer ? "WHAT " + mp.upd.latest + " BRINGS" : "WHAT'S NEW"; visible: changes.count > 0 }
            Repeater {
                id: changes
                model: {
                    const out = []
                    const log = (mp.info && mp.info.changelog) || []
                    for (const s of log.slice(0, mp.upd.newer ? 1 : 2))
                        for (const g of s.groups) out.push({ version: s.version, title: g.title || s.version, note: g.note, items: g.items })
                    return out
                }
                Card {
                    id: chg
                    required property var modelData
                    required property int index
                    property bool whole: false
                    studio: mp
                    width: Math.min(mainCol.width, mp.d(940))
                    fkey: "chg:" + index
                    act: whole ? "Show less" : "Read all"
                    desc: "<b>" + modelData.title + "</b> " + modelData.items.length + (modelData.items.length === 1 ? " change" : " changes") + " · " + (modelData.version === "Unreleased" ? "not in a release yet" : "in " + modelData.version)
                    onActivated: { whole = !whole; mp.relensSoon(); Qt.callLater(() => mp.ensureVisible(chg)) }
                    Column {
                        width: parent.width
                        spacing: mp.d(10)
                        Row {
                            spacing: mp.d(10)
                            Text { text: chg.modelData.title; color: mp.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(18) }
                            Text { anchors.baseline: parent.children[0].baseline; text: chg.modelData.version === "Unreleased" ? "next version" : chg.modelData.version; color: mp.look.primary; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: mp.d(13.5) }
                        }
                        Repeater {
                            model: chg.whole ? chg.modelData.items : chg.modelData.items.slice(0, 2)
                            Row {
                                required property string modelData
                                spacing: mp.d(10)
                                Rectangle { y: mp.d(9); width: mp.d(5); height: width; radius: width / 2; color: mp.look.primary }
                                Text { width: chg.width - 2 * chg.pad - mp.d(15); text: modelData; wrapMode: Text.WordWrap; maximumLineCount: chg.whole ? 40 : 2; elide: Text.ElideRight
                                       color: mp.look.fg; opacity: 0.86; font.family: Tokens.font.ui; font.pixelSize: mp.d(15); lineHeight: 1.12 }
                            }
                        }
                        Text { visible: !chg.whole && chg.modelData.items.length > 2; text: "+ " + (chg.modelData.items.length - 2) + " more"; color: mp.look.fgDim; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: mp.d(14) }
                    }
                }
            }
        }
    }

    // ---- Health
    Component {
        id: healthC
        Column {
            width: mainCol.width
            spacing: mp.d(18)
            readonly property var fails: mp.health ? mp.health.checks.filter(c => !c.ok) : []
            readonly property var passes: mp.health ? mp.health.checks.filter(c => c.ok) : []
            Card {
                studio: mp
                width: Math.min(parent.width, mp.d(940))
                fkey: "hl:run"
                act: "Run again"
                desc: "<b>Run the checks again</b> Every piece Atom puts outside its folder, the units, the shell, the bars."
                tint: C.alpha(C.mix(mp.look.surfaceLowest, !mp.health ? mp.look.fgDim : mp.health.bad ? mp.look.bad : mp.look.ok, 0.14), 0.7)
                onActivated: mp.runDoctor()
                Row {
                    spacing: mp.d(24)
                    Rectangle {
                        width: mp.d(72); height: width; radius: width / 2
                        color: C.alpha(!mp.health ? mp.look.fg : mp.health.bad ? mp.look.bad : mp.look.ok, 0.16)
                        Glyph { anchors.centerIn: parent; icon: mp.busy === "doctor" ? "progress_activity" : !mp.health ? "health_and_safety" : mp.health.bad ? "build" : "verified"
                                size: mp.d(38); color: !mp.health ? mp.look.fg : mp.health.bad ? mp.look.bad : mp.look.ok }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: mp.d(8)
                        Text { text: mp.busy === "doctor" ? "Checking every piece…" : !mp.health ? "Not checked yet" : mp.health.bad ? (mp.health.bad === 1 ? "One thing to fix" : mp.health.bad + " things to fix") : "Everything's in place"
                               color: mp.look.fg; font.family: mp.wideFamily; font.variableAxes: mp.wideAxes(112, 600); font.pixelSize: mp.d(28) }
                        Text { text: mp.health ? mp.health.checks.length + " checks · run " + mp.ago(mp.health.now) + (mp.actKey ? " · " + mp.actKey + " runs them again" : "") : mp.actKey ? mp.actKey + " runs them" : "Run the checks"
                               color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(15) }
                    }
                }
            }
            Heading { studio: mp; text: "TO FIX"; visible: parent.fails.length > 0 }
            Repeater {
                model: parent.fails
                Card {
                    id: fc
                    required property var modelData
                    required property int index
                    studio: mp
                    width: Math.min(mainCol.width, mp.d(940))
                    fkey: "fix:" + index
                    act: "Copy the fix"
                    desc: "<b>Copy the fix</b> Paste it in a terminal."
                    onActivated: mp.copy(modelData.fix, "The fix")
                    Column {
                        width: parent.width
                        spacing: mp.d(10)
                        Row {
                            spacing: mp.d(10)
                            Text { text: "error"; color: mp.look.bad; font.family: Tokens.font.icons; font.pixelSize: mp.d(22) }
                            Text { width: fc.width - 2 * fc.pad - mp.d(32); text: fc.modelData.what; wrapMode: Text.WordWrap; color: mp.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(17) }
                        }
                        Rectangle {
                            width: parent.width; height: fixT.height + mp.d(20); radius: mp.d(12)
                            color: C.alpha(mp.look.surfaceLowest, 0.6)
                            Text { id: fixT; x: mp.d(14); y: mp.d(10); width: parent.width - mp.d(28); text: fc.modelData.fix; wrapMode: Text.WrapAnywhere
                                   color: mp.look.fg; opacity: 0.9; font.family: Tokens.font.mono; font.pixelSize: mp.d(14) }
                        }
                    }
                }
            }
            Heading { studio: mp; text: "IN PLACE"; visible: parent.passes.length > 0 }
            Card {
                id: okCard
                visible: parent.passes.length > 0
                studio: mp
                width: Math.min(parent.width, mp.d(940))
                fkey: "hl:ok"
                act: "Run again"
                desc: "<b>In place</b> " + parent.passes.length + " checks pass."
                onActivated: mp.runDoctor()
                readonly property var list: parent.passes
                Grid {
                    columns: 2
                    columnSpacing: mp.d(24); rowSpacing: mp.d(10)
                    Repeater {
                        model: okCard.list
                        Row {
                            required property var modelData
                            spacing: mp.d(8)
                            Text { text: "check"; color: mp.look.ok; font.family: Tokens.font.icons; font.pixelSize: mp.d(18) }
                            Text { width: (okCard.width - 2 * okCard.pad - mp.d(24)) / 2 - mp.d(26); text: modelData.what; elide: Text.ElideRight; color: mp.look.fg; opacity: 0.82; font.family: Tokens.font.ui; font.pixelSize: mp.d(14) }
                        }
                    }
                }
            }
        }
    }

    // ---- Credits
    Component {
        id: creditsC
        Column {
            id: cr
            width: mainCol.width
            spacing: mp.d(16)
            readonly property real cardW: Math.floor((width - 2 * mp.d(16)) / 3)
            Heading { studio: mp; text: "BUILT BY"; topPadding: 0 }
            Card {
                id: viviaCard
                studio: mp
                width: Math.min(parent.width, mp.d(940))
                fkey: "who:viviatech"
                act: "Open ViVia Technologies"
                desc: "<b>ViVia Technologies</b> Creators & maintainers of Atom Desktop · viviatechnologies.com"
                onActivated: mp.openUrl("https://viviatechnologies.com/atom/", "ViVia Technologies")
                Row {
                    spacing: mp.d(16)
                    Rectangle {
                        width: mp.d(54); height: width; radius: width / 2
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: mp.look.primary }
                            GradientStop { position: 1; color: mp.look.tertiary } }
                        Text { anchors.centerIn: parent; text: "V"; color: "#ffffff"; font.family: mp.wideFamily; font.variableAxes: mp.wideAxes(112, 700); font.pixelSize: mp.d(24) }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: mp.d(5)
                        Text { text: "ViVia Technologies"; color: mp.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(18) }
                        Text { width: viviaCard.width - 2 * viviaCard.pad - mp.d(70); elide: Text.ElideRight; text: "Creators & maintainers · viviatechnologies.com/atom"; color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14) }
                    }
                }
            }
            Heading { studio: mp; text: "PEOPLE" }
            Flow {
                width: parent.width
                spacing: mp.d(16)
                Repeater {
                    model: (mp.info && mp.info.contributors) || []
                    Card {
                        id: pc
                        required property var modelData
                        required property int index
                        readonly property string link: modelData.name === "Claude" ? "https://claude.com/claude-code"
                                                       : modelData.name === "Gemini" ? "https://gemini.google.com"
                                                       : ""
                        studio: mp
                        width: cr.cardW
                        fkey: "who:" + index
                        act: link ? "Open their page" : ""
                        desc: "<b>" + modelData.name + "</b> " + modelData.role + " · in " + modelData.commits + " commits"
                        onActivated: mp.openUrl(link, modelData.name + "'s page")
                        Row {
                            spacing: mp.d(16)
                            Rectangle {
                                width: mp.d(54); height: width; radius: width / 2
                                gradient: Gradient { orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: pc.index === 0 ? mp.look.primary : mp.look.secondary }
                                    GradientStop { position: 1; color: pc.index === 0 ? mp.look.tertiary : mp.look.primary } }
                                Text { anchors.centerIn: parent; text: pc.modelData.name.slice(0, 1).toUpperCase(); color: "#ffffff"; font.family: mp.wideFamily; font.variableAxes: mp.wideAxes(112, 700); font.pixelSize: mp.d(24) }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: mp.d(5)
                                Text { text: pc.modelData.name; color: mp.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(18) }
                                Text { width: pc.width - 2 * pc.pad - mp.d(70); elide: Text.ElideRight; text: pc.modelData.role + " · " + pc.modelData.commits + " commits"; color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14) }
                            }
                        }
                    }
                }
            }
            Repeater {
                model: (mp.info && mp.info.credits) || []
                Column {
                    id: grp
                    required property var modelData
                    required property int index
                    width: cr.width
                    spacing: mp.d(16)
                    Heading { studio: mp; text: grp.modelData.name.toUpperCase() }
                    Flow {
                        width: parent.width
                        spacing: mp.d(16)
                        Repeater {
                            model: grp.modelData.items
                            Card {
                                id: pk
                                required property var modelData
                                required property int index
                                studio: mp
                                width: cr.cardW
                                pad: mp.d(18)
                                fkey: "pkg:" + grp.index + ":" + index
                                act: "Open its page"
                                desc: "<b>" + modelData.name + "</b> " + modelData.what + (modelData.by ? " · by " + modelData.by : "") + " · " + modelData.license
                                onActivated: mp.openUrl(modelData.url, modelData.name + "'s page")
                                Column {
                                    width: parent.width
                                    spacing: mp.d(6)
                                    Item {
                                        width: parent.width; height: nm.height
                                        Text { id: nm; width: parent.width - vr.width - mp.d(8); elide: Text.ElideRight; text: pk.modelData.name; color: mp.look.fg; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(16.5) }
                                        Text { id: vr; anchors.right: parent.right; anchors.baseline: nm.baseline
                                               text: pk.modelData.version || (pk.modelData.installed === false ? "not installed" : "")
                                               color: pk.modelData.installed === false ? mp.look.fgDim : mp.look.primary; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: mp.d(13); font.features: { "tnum": 1 } }
                                    }
                                    Text { width: parent.width; text: pk.modelData.what; elide: Text.ElideRight; color: mp.look.fg; opacity: 0.78; font.family: Tokens.font.ui; font.pixelSize: mp.d(14) }
                                    Text { width: parent.width; elide: Text.ElideRight; text: [pk.modelData.license, pk.modelData.by || "", pk.modelData.optional ? "optional" : ""].filter(Boolean).join(" · ")
                                           color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(12.5) }
                                }
                            }
                        }
                    }
                }
            }
            Text {
                topPadding: mp.d(10)
                width: parent.width; wrapMode: Text.WordWrap
                text: "Atom Desktop by ViVia Technologies is free software under the " + ((mp.info && mp.info.license) || "GPL-3.0-or-later") + ". Every project above keeps its own license."
                color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(14)
            }
        }
    }

    // ---- This machine
    Component {
        id: systemC
        Column {
            width: mainCol.width
            spacing: mp.d(18)
            Row {
                spacing: mp.d(12)
                StudioChip { studio: mp; fkey: "sys:first"; icon: "flag"; text: "First steps"; act: "Open"
                             desc: "<b>First steps</b> A few things to try, Atom's keys, and what a new login still brings."
                             onActivated: Welcome.show(Shell.screen) }
                StudioChip { studio: mp; fkey: "sys:copy"; icon: "content_copy"; text: "Copy for a bug report"; act: "Copy"
                             desc: "<b>Copy for a bug report</b> The version, the machine, the features on and anything Health found."
                             onActivated: mp.copy(mp.bugReport(), "The report") }
                StudioChip { studio: mp; fkey: "sys:issue"; icon: "bug_report"; text: "Report an issue"; act: "Open"; visible: !!mp.repo.url
                             desc: "<b>Report an issue</b> Opens a new issue on GitHub (paste the report in it)."
                             onActivated: mp.openUrl(mp.repo.url + "/issues/new", "GitHub") }
                StudioChip { studio: mp; fkey: "sys:repo"; icon: "code"; text: "Source"; act: "Open"; visible: !!mp.repo.url
                             desc: "<b>Source</b> Atom Desktop on GitHub (ViVia Technologies)."
                             onActivated: mp.openUrl(mp.repo.url, "GitHub") }
                StudioChip { studio: mp; fkey: "sys:site"; icon: "language"; text: "Website"; act: "Open"
                             desc: "<b>Website</b> Atom Desktop on viviatechnologies.com."
                             onActivated: mp.openUrl("https://viviatechnologies.com/atom/", "viviatechnologies.com") }
                StudioChip { studio: mp; fkey: "sys:folder"; icon: "folder_open"; text: "Its folder"; act: "Open"
                             desc: "<b>Its folder</b> Where Atom lives: ~/.config/plasma-rice."
                             onActivated: mp.openUrl("file://" + sh.home + "/.config/plasma-rice", "the folder") }
            }
            Card {
                id: facts
                studio: mp
                width: Math.min(parent.width, mp.d(940))
                fkey: "sys:facts"
                act: "Copy"
                desc: "<b>This machine</b>" + (mp.actKey ? " " + mp.actKey + " copies it all for a bug report." : " Version, hardware and environment.")
                onActivated: mp.copy(mp.bugReport(), "The report")
                readonly property var rows: [
                    ["Atom Desktop", mp.version + (mp.repo.commit ? "  ·  " + mp.repo.commit + (mp.repo.dirty ? ", local changes" : "") : ""), ""],
                    ["Plasma", mp.sys.plasma || "?", mp.sys.supported ? "ok" : "warn"],
                    ["Frameworks", mp.sys.frameworks || "?", ""],
                    ["Qt", mp.sys.qt || "?", ""],
                    ["Session", mp.sys.session || "?", mp.sys.session && mp.sys.session !== "Wayland" ? "warn" : ""],
                    ["System", mp.sys.os || "?", ""],
                    ["Kernel", mp.sys.kernel || "?", ""],
                    ["Processor", mp.sys.cpu || "", ""],
                    ["Memory", mp.sys.memory || "", ""],
                ].concat((mp.sys.gpus || []).map((g, i) => [mp.sys.gpus.length > 1 ? "Graphics " + (i + 1) : "Graphics", g, ""])).filter(r => r[1])
                Column {
                    width: parent.width
                    spacing: mp.d(12)
                    Repeater {
                        model: facts.rows
                        Row {
                            required property var modelData
                            spacing: mp.d(18)
                            Text { width: mp.d(150); text: modelData[0]; color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(15) }
                            Text { text: modelData[1]; color: mp.look.fg; font.family: Tokens.font.ui; font.weight: Font.Medium; font.pixelSize: mp.d(15) }
                            Text { visible: modelData[2] !== ""; text: modelData[2] === "ok" ? "check_circle" : "warning"; color: modelData[2] === "ok" ? mp.look.ok : mp.look.bad
                                   font.family: Tokens.font.icons; font.pixelSize: mp.d(18) }
                            Text { visible: modelData[2] === "warn"; text: modelData[0] === "Plasma" ? "made for " + mp.sys.supportedPlasma + ": parts may break" : "made for Wayland"
                                   color: mp.look.bad; font.family: Tokens.font.ui; font.pixelSize: mp.d(14) }
                        }
                    }
                }
            }
            Heading { studio: mp; text: "FEATURES ON THIS MACHINE" }
            Card {
                id: feats
                studio: mp
                width: Math.min(parent.width, mp.d(940))
                fkey: "sys:features"
                act: ""
                readonly property var list: (mp.info && mp.info.features) || []
                desc: "<b>Features</b> " + list.filter(f => f.on).length + " of " + list.length + " on · each is auto, on or off under features in ~/.config/atom-plasma/settings.json"
                Grid {
                    columns: 2
                    columnSpacing: mp.d(24); rowSpacing: mp.d(14)
                    Repeater {
                        model: feats.list
                        Row {
                            required property var modelData
                            spacing: mp.d(10)
                            Rectangle { y: mp.d(6); width: mp.d(10); height: width; radius: width / 2; color: modelData.on ? mp.look.primary : "transparent"
                                        border.width: modelData.on ? 0 : mp.d(1.5); border.color: mp.look.fgDim }
                            Column {
                                spacing: mp.d(3)
                                width: (feats.width - 2 * feats.pad - mp.d(24)) / 2 - mp.d(20)
                                Text { text: modelData.id.replace(/_/g, " ").replace(/^./, c => c.toUpperCase()) + (modelData.setting !== "auto" ? "  (set " + modelData.setting + ")" : "")
                                       color: modelData.on ? mp.look.fg : mp.look.fgDim; font.family: Tokens.font.ui; font.weight: Font.DemiBold; font.pixelSize: mp.d(15) }
                                Text { width: parent.width; elide: Text.ElideRight
                                       text: modelData.on || !modelData.missing.length ? modelData.what : "needs " + modelData.missing.join(", ").replace(/_/g, " ")
                                       color: mp.look.fgDim; font.family: Tokens.font.ui; font.pixelSize: mp.d(13) }
                            }
                        }
                    }
                }
            }
        }
    }

    LensLayer { page: mp }
    LensFooter {
        page: mp
        x: mp.sideMargin
        width: mp.width - 2 * mp.sideMargin
        hints: {
            const f = mp.focused, pad = mp.padHints
            return (f && f.act ? [[pad ? ["A"] : ["Enter"], f.act]] : []).concat([[pad ? ["LB", "RB"] : ["Tab"], "Section"], [pad ? ["B"] : ["Esc"], mp.launcher.door === "manager" && (!f || f.inSide) ? "Close" : "Back"]])
        }
    }
    LensNews { page: mp }

    Component.onCompleted: load()
}
