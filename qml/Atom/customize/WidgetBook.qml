import QtQuick
import Atom
import Rice

// The settings of the KDE widget being looked at, as rows like any other's: widget/Reader.qml reads KDE's own pages, places/kde.js says how
// each control is drawn, Choices takes the choices here ("widget.<control>"). One widget at a time.
FocusScope {
    id: book
    required property Choices c
    property var applet: null                   // whose
    readonly property bool can: !book.applet || host.status !== Loader.Error
    readonly property Item reader: host.item ? host.item.content : null

    readonly property var pages: book.reader ? JSON.parse(book.reader.pagesSaid) : []
    readonly property int page: book.reader ? book.reader.page : -1
    readonly property var rows: book.reader ? JSON.parse(book.reader.rowsSaid) : []
    readonly property var asks: book.reader ? JSON.parse(book.reader.asksSaid) : null      // what a button wants to know (Reader.qml)
    readonly property string trouble: book.reader ? book.reader.trouble : ""
    readonly property var controls: {           // id -> what it is and says now
        const out = {}
        for (const r of book.rows) { out[r.id] = r; for (const i of r.items || []) { out[i.id] = i; for (const p of i.parts) out[p.id] = p } }
        return out
    }
    function value(id) {
        const r = book.controls[id]
        return !r ? undefined : r.on !== undefined ? r.on : r.at !== undefined ? r.at : r.value
    }
    function put(id, v) { if (book.reader) book.reader.act(Number(id), JSON.stringify(v)) }
    function press(id) { if (book.reader) book.reader.act(Number(id), "true") }
    function move(id, by) { if (book.reader) book.reader.move(Number(id), by) }
    function answer(v) { if (book.reader) book.reader.answer(JSON.stringify(v)) }
    function picture(id) { return book.reader ? book.reader.item(id) : null }
    function open(i) { if (book.reader) { book.c.write(); book.reader.open(i) } }

    // KDE's pages ask for the keyboard as they come (some with forceActiveFocus: past the scope), and nobody sees them: it goes back to who had it
    property Item typing: null
    readonly property Item keyed: book.Window.activeFocusItem
    function within(it) { for (let p = it; p; p = p.parent) if (p === book) return true; return false }
    onKeyedChanged: if (book.within(book.keyed)) Qt.callLater(book.giveBack); else if (book.keyed) book.typing = book.keyed
    function giveBack() { if (book.within(book.Window.activeFocusItem) && book.typing) book.typing.forceActiveFocus() }

    width: 860; height: 900
    // (made anew for each: its engine is the widget's)
    Loader { id: host; active: false; onLoaded: item.applet = book.applet }
    onAppletChanged: { host.active = false; if (!book.applet) return; host.setSource("widget/Settings.qml"); host.active = true }
    property int first: 0                       // the page it opens on
    onReaderChanged: if (book.reader && book.reader.page < 0) book.reader.open(book.first)
    onRowsChanged: if (Shell.debug && book.reader) console.warn("ATOM customize widget", JSON.stringify({ widget: book.applet.pluginName, page: book.page, pages: book.pages, trouble: book.trouble, rows: book.rows }))
    onAsksChanged: if (Shell.debug && book.asks) console.warn("ATOM customize widget asks", JSON.stringify(book.asks))
    Connections {
        target: book.reader
        // what it was, for Undo: its own step, by the widget
        function onChanged(was, now) { book.c.model.run("widget", book.c.model.riceCmd(["undo", "--widget", String(book.applet.id), was, now, String(book.applet.title)])) }
    }
    Connections { target: book.c.model; function onTurned() { if (book.reader) again.restart() } }
    Timer { id: again; interval: 400; onTriggered: if (book.reader) book.reader.open(book.reader.page) }       // (undone: read anew)
}
