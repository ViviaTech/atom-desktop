import QtQuick
import Atom
import Rice

// The clock, in one of its faces (the option `face`; qml/AtomLock/README.md has what a face is): the quiet one is drawn right here
// (Quiet.qml), the others are the lock screen's own. A face covers its whole screen as it does there, so it's laid out from the
// screen's corner; its window is no larger than what it draws (`bounds`), and every click goes through it, but on a message that
// wants one. One that doesn't load leaves the quiet clock in its place.
DeskWidget {
    id: clock
    readonly property var worn: at.face || null
    readonly property string file: worn ? worn.url : ""
    property string broken: ""
    readonly property bool plain: file === "" || file === broken
    readonly property Item face: loader.fits ? loader.item : null
    readonly property var box: at.box || ({ x: 0, y: 0, w: width, h: height })
    shown: plain || face !== null
    speaks: true

    // ---- the quiet one
    Quiet {
        id: quiet
        visible: clock.plain
        clock: clock
        place: clock.file === "" && clock.worn ? clock.worn.d.place : ({})
        width: clock.file === "" ? parent.width : Math.min(parent.width, Math.round(552 * clock.u))
        height: clock.file === "" ? parent.height : Math.min(parent.height, Math.round(248 * clock.u))
        x: (parent.width - width) * clock.lean
    }
    shadow: plain                               // (a face has its own)
    words: plain ? quiet.words : []
    inset: plain ? quiet.pad : 0
    plate: plain ? Qt.rect(quiet.x + quiet.filled.x, quiet.filled.y, quiet.filled.width, quiet.filled.height) : bounds
    cutFrom: plain ? quiet.cutFrom : 0
    textSize: plain ? quiet.statusSize : 22 * u
    touch: plain ? [quiet] : notes.visible ? [notes] : []
    perches: plain ? quiet.perches : face ? [onBox(face.perch)] : []
    bounds: plain ? Qt.rect(0, 0, width, height) : face ? onBox(face.bounds) : Qt.rect(0, 0, 1, 1)
    function onBox(r) { return Qt.rect(r.x - box.x, r.y - box.y, r.width, r.height) }

    // ---- the others
    Loader {
        id: loader
        x: -clock.box.x; y: -clock.box.y
        width: clock.worn ? clock.worn.d.w : 1; height: clock.worn ? clock.worn.d.h : 1
        readonly property string file: clock.plain ? "" : clock.file
        onFileChanged: load()
        Component.onCompleted: load()
        function load() {
            if (!file) source = ""
            else if (String(source) !== file) setSource(file, { desk: true, still: clock.still || Tokens.ms(100) === 0, d: given(), now: clock.desk.now })
        }
        readonly property bool fits: status === Loader.Ready && !!item && item.bounds !== undefined && item.perch !== undefined && item.d !== undefined
        onStatusChanged: if (status === Loader.Error) refuse("doesn't load")
        function refuse(why) {
            console.warn("atom desk: this clock " + why + ", the quiet one stays:", source)
            const bad = clock.file
            Qt.callLater(() => { if (clock) clock.broken = bad })          // (not from inside the Loader's own change)
        }
        function given() { return clock.worn ? Object.assign({}, clock.worn.d, { primary: String(clock.pal.primary), hours: Prefs.hours }) : null }
        onLoaded: {
            if (!fits) return refuse("isn't a LockFace")
            item.d = Qt.binding(() => given())
            item.now = Qt.binding(() => clock.desk.now)
            item.weather = Qt.binding(() => {
                const w = clock.desk.weather
                return w && w.now && w.now.temp !== undefined ? { temp: w.now.temp, sky: Sky.word(w.now.code), at: w.updated || 0 } : {}
            })
            // (the desktop's own part of the contract: a face that isn't a LockFace may not have it)
            if (item.dateStyle !== undefined) item.dateStyle = Qt.binding(() => clock.options.date)
            if (item.aside !== undefined) item.aside = Qt.binding(() => clock.aside)
            if (item.notice !== undefined) item.notice = Qt.binding(() => clock.notice)
        }
    }
    // the message, where a click on it does something
    MouseArea {
        id: notes
        readonly property Item said: clock.face && clock.face.noticeItem !== undefined ? clock.face.noticeItem : null
        readonly property rect at: {
            let x = 0, y = 0
            for (let p = said; p && p !== clock; p = p.parent) { x += p.x; y += p.y }
            return said ? Qt.rect(x, y, said.width, said.height) : Qt.rect(0, 0, 0, 0)
        }
        visible: !!said && said.visible && !!clock.notice && !!clock.notice.onClick
        x: at.x; y: at.y; width: at.width; height: at.height
        cursorShape: Qt.PointingHandCursor
        onClicked: if (clock.notice && clock.notice.onClick) clock.notice.onClick()
    }
}
