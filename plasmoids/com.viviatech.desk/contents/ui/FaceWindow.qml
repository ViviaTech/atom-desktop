import QtQuick
import Atom
import Rice
import "Weather.js" as W

// The desktop's clock as one of the lock screen's faces (settings desk.clock; atom/deskclock.py writes the screen's
// `_clock`: { face, url, d }): qml/AtomLock's own Face.qml (its README.md has the contract), given the desk's time, weather,
// date style, music line and the modules' message. The window is as large as what the face draws (`bounds`) and every click
// goes through it to the desktop, but on a module's figure and on a message that wants one.
//
// New places (another wallpaper, the depth effect's finds) come with a fade: the face shows `given`, which follows `wanted`
// while nothing is to be seen. New colours come as they are. A face that doesn't load gives the quiet clock its place back
// (`d.broken`).
//
// The modules' overlays (`_desk.overlays`) get what ClockWindow gives them (its header): this window, with the same names,
// and `col`, `timeRow`, `anchorItem` that put their figure on the face's `perch`.
DeskWindow {
    id: fw
    shown: wanted !== null
    readonly property var wanted: d.clock
    property var given: null
    readonly property Item it: loader.status === Loader.Ready ? loader.item : null
    readonly property var at: placed || box || { x: 0, y: 0, w: 1, h: 1 }     // this window on its screen

    // ---- what the overlays read
    readonly property bool dark: !!it && !!it.place && it.place.ink === "dark"
    readonly property color accent: dark ? C.mix(d.pal.primary, "#000000", 0.3) : C.mix(d.pal.primary, "#ffffff", 0.08)
    readonly property bool right: !!it && it.perch.x + it.perch.width / 2 > modelData.width / 2
    readonly property real bh: d.lay ? d.lay.clock.h : 216                       // (the quiet clock's: a figure keeps its size)
    readonly property int timeSize: Math.round(bh * 0.36)
    readonly property int statusSize: it ? Math.round(22 * it.u) : 12
    Notices { id: notices }
    readonly property bool updateNoticeClaimed: notices.updatesClaimed
    readonly property var activeNotice: notices.top
    function setNotice(id, spec) { notices.set(id, spec) }
    function clearNotice(id) { notices.clear(id) }

    // ---- what it shows
    function same_(a, b) {
        const k = c => JSON.stringify([c.url, c.d.w, c.d.h, c.d.places, c.d.masks])
        return k(a) === k(b)
    }
    function take() {
        if (!wanted) return                     // (it fades out as it is)
        if (!given || same_(given, wanted)) given = wanted
        else swap.restart()
    }
    onWantedChanged: take()
    Component.onCompleted: take()
    onVisibleChanged: if (!visible && !wanted) given = null
    onGivenChanged: {
        const url = given ? given.url : ""
        if (String(loader.source) !== url) loader.setSource(url, { desk: true, still: Tokens.ms(100) === 0 })
    }
    SequentialAnimation {
        id: swap
        NumberAnimation { target: room; property: "opacity"; to: 0; duration: Tokens.slow; easing.type: Tokens.exit }
        ScriptAction { script: if (fw.wanted) fw.given = fw.wanted }
        PauseAnimation { duration: Tokens.fast + 120 }       // (the window moves meanwhile: DeskWindow's `relocate`)
        NumberAnimation { target: room; property: "opacity"; to: 1; duration: Tokens.ms(700); easing.type: Tokens.enter }
    }
    readonly property var player: d.player
    readonly property string playing: !d.desk.media && d.desk.music !== false && player && player.present
                                      ? "♫  " + player.track + (player.artist ? " — " + player.artist : "") : ""

    // ---- where it stands
    readonly property bool figures: overlays.count > 0 && !!it && it.perch.width > 0
    box: {
        if (!it || !given || it.width < 1) return null
        let r = it.bounds
        if (figures) r = it.both(r, it.roomy(Qt.rect(it.perch.x + it.perch.width / 2 - bh * 1.5, it.perch.y - bh * 0.42, bh * 3, bh * 0.42), 0))
        return { x: Math.round(r.x), y: Math.round(r.y), w: Math.max(1, Math.round(r.width)), h: Math.max(1, Math.round(r.height)) }
    }
    property var noticeRect: null               // the message, when a click on it does something
    function findNotice() {
        const n = it ? it.noticeItem : null
        if (!n || !n.visible || !activeNotice || !activeNotice.onClick) { noticeRect = null; return }
        const p = n.mapToItem(stage, 0, 0)
        noticeRect = { x: p.x, y: p.y, width: n.width, height: n.height }
    }
    onActiveNoticeChanged: soon.restart()
    onPlacedChanged: soon.restart()
    Timer { id: soon; interval: 60; onTriggered: fw.findNotice() }
    Connections {
        target: fw.it
        function onComeChanged() { if (fw.it && fw.it.come === 1) soon.restart() }
        ignoreUnknownSignals: true
    }
    inputAreas: {
        const out = noticeRect ? [noticeRect] : []
        for (let i = 0; i < overlays.count; i++) {
            const o = overlays.itemAt(i), one = o ? o.item : null
            for (const t of one && one.touch ? one.touch : [])
                if (t && t.visible) out.push({ x: t.x, y: t.y, width: t.width, height: t.height })
        }
        return out
    }

    Item {
        id: stage
        anchors.fill: parent
        clip: true
        Item {
            id: room
            anchors.fill: parent
            Loader {
                id: loader
                x: -fw.at.x; y: -fw.at.y
                width: fw.modelData.width; height: fw.modelData.height
                onStatusChanged: if (status === Loader.Error) {
                    console.warn("atom desk: this clock doesn't load, the quiet one stays:", source)
                    const url = String(source)
                    Qt.callLater(() => { if (fw && fw.d) fw.d.broken = url })     // (not from inside the Loader's own change)
                }
                onLoaded: {
                    item.d = Qt.binding(() => fw.given ? Object.assign({}, fw.given.d, { primary: String(fw.d.pal.primary) }) : null)
                    item.now = Qt.binding(() => fw.d.now)
                    item.weather = Qt.binding(() => {
                        const w = fw.d.weather
                        return w && w.now && w.now.temp !== undefined ? { temp: w.now.temp, sky: W.word(w.now.code), at: w.updated || 0 } : {}
                    })
                    // (the desktop's own part of the contract: a face that isn't a LockFace may not have it)
                    if (item.dateStyle !== undefined) item.dateStyle = Qt.binding(() => Prefs.get("desk.date"))
                    if (item.aside !== undefined) item.aside = Qt.binding(() => fw.playing)
                    if (item.notice !== undefined) item.notice = Qt.binding(() => fw.activeNotice)
                }
            }
            Item { id: column }
            Item {
                id: row
                x: fw.it ? fw.it.perch.x - fw.at.x : 0
                y: fw.it ? fw.it.perch.y - fw.at.y - Math.round(fw.timeSize * 0.2) : 0
                Item { id: perch; width: fw.it ? fw.it.perch.width : 0 }
            }
            Repeater {
                id: overlays
                model: fw.shown && fw.d.desk.overlays ? fw.d.desk.overlays : []
                Loader {
                    required property var modelData
                    anchors.fill: parent
                    active: fw.it !== null
                    source: modelData && modelData.qml ? "file://" + modelData.qml : ""
                    onLoaded: {
                        item.clockWindow = Qt.binding(() => fw)
                        item.desk = Qt.binding(() => fw.d)
                        item.anchorItem = perch
                        item.col = column
                        item.timeRow = row
                    }
                }
            }
            MouseArea {
                visible: fw.noticeRect !== null
                x: fw.noticeRect ? fw.noticeRect.x : 0; y: fw.noticeRect ? fw.noticeRect.y : 0
                width: fw.noticeRect ? fw.noticeRect.width : 0; height: fw.noticeRect ? fw.noticeRect.height : 0
                cursorShape: Qt.PointingHandCursor
                onClicked: if (fw.activeNotice && fw.activeNotice.onClick) fw.activeNotice.onClick()
            }
        }
    }
}
