import QtQuick
import QtCore
import Atom
import Rice

// The update check's word on the desktop's clock (its figure, which stands nowhere: it only says something), from
// ~/.local/state/rice/cachy-update.json. Where another figure sees to the updates itself (Clawd does) this one stays silent.
DeskFigure {
    id: ov
    readonly property string stateDir: String(StandardPaths.writableLocation(StandardPaths.HomeLocation)).replace(/^file:\/\//, "") + "/.local/state/rice"
    property var notice: null
    readonly property bool active: notice !== null && !(Number(notice.ack) > 0)
    readonly property bool speaks: active && !!widget && !widget.sees("updates")
    readonly property string level: active ? String(notice.level ?? "important") : ""
    readonly property string title: active ? String(notice.title ?? "Important system update") : ""
    readonly property string msg: active ? String(notice.msg ?? "") : ""

    RiceShell {
        id: sh
        onNewData: (source, data) => disconnectSource(source)
    }
    WatchedJson {
        id: file
        path: ov.stateDir + "/cachy-update.json"
        active: !ov.still
        onChanged: ov.notice = file.value
    }
    Timer { interval: 60000; running: ov.awake && !ov.still; repeat: true; onTriggered: file.read() }

    function dismiss() {
        if (!notice) return
        notice = Object.assign({}, notice, { ack: Math.floor(Date.now() / 1000) })
        sh.connectSource('python3 "$HOME/.config/plasma-rice/modules/update-check/bin/update-check.py" --ack #uack')
    }

    function tell() {
        if (!widget) return
        if (!speaks) return widget.hush("update_check")
        widget.say("update_check", { priority: 40, text: (title ? title + " — " : "") + msg, wrap: true, onClick: () => ov.dismiss(),
                                     color: String(level === "urgent" ? desk.pal.red : level === "important" ? desk.pal.orange : widget.accent) })
    }
    onWidgetChanged: tell()
    onSpeaksChanged: tell()
    onTitleChanged: tell()
    onMsgChanged: tell()
    onLevelChanged: tell()
    Component.onDestruction: if (widget) widget.hush("update_check")
}
